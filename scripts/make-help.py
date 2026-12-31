"""Compile the editable HELP catalog into color-coded ROM pages."""
import argparse
from itertools import groupby
import json
from pathlib import Path
from asm_header import ASM_HEADER
import re

CATEGORIES = ("reference", "dos", "commands", "basic", "kernal", "info")
COLORS = {
    "white": 1, "red": 2, "cyan": 3, "purple": 4, "dark-green": 5,
    "yellow": 7, "orange": 8, "brown": 9, "light-red": 10, "dark-gray": 11,
    "middle-gray": 12, "green": 13, "light-green": 13, "light-blue": 14,
    "gray": 15, "light-gray": 15,
}
SCREEN_WIDTH = 64
WIDTH = SCREEN_WIDTH - 2
TOPIC_WIDTH = 16
MAX_TOPIC_LABEL = TOPIC_WIDTH - 3
PAGE_ROWS = 16
SPAN = re.compile(r"\[([a-z-]+|/)\]")


def printable(text):
    encoded = text.upper().replace("Π", "~").encode("ascii")
    if any(byte < 32 or byte > 126 for byte in encoded):
        raise ValueError(f"Invalid display text: {text!r}")
    return encoded


def colored_cells(paragraph):
    color = COLORS["white"]
    highlighted = False
    cells = []
    start = 0
    for match in SPAN.finditer(paragraph):
        cells.extend((byte, color) for byte in printable(paragraph[start:match.start()]))
        name = match[1]
        if name == "/" and highlighted:
            color = COLORS["white"]
            highlighted = False
        elif name in COLORS and not highlighted:
            color = COLORS[name]
            highlighted = True
        else:
            raise ValueError(f"Invalid color span in {paragraph!r}")
        start = match.end()
    if highlighted:
        raise ValueError(f"Unclosed color span in {paragraph!r}")
    cells.extend((byte, color) for byte in printable(paragraph[start:]))
    return cells


def colored_words(paragraph):
    words = []
    word = []
    for cell in colored_cells(paragraph):
        if cell[0] == 32:
            if word:
                words.append(word)
                word = []
        else:
            word.append(cell)
    if word:
        words.append(word)
    return words


def wrap(paragraph):
    row = []
    for word in colored_words(paragraph):
        if len(word) > WIDTH:
            raise ValueError(f"Word exceeds {WIDTH} cells: {paragraph!r}")
        if row and len(row) + 1 + len(word) > WIDTH:
            yield row
            row = []
        if row:
            row.append((32, row[-1][1]))
        row.extend(word)
    yield row


def detail_rows(paragraphs):
    for paragraph in paragraphs:
        if isinstance(paragraph, str):
            yield from wrap(paragraph)
            continue
        if not isinstance(paragraph, dict) or set(paragraph) != {"line"}:
            raise ValueError("HELP detail expects a paragraph or a fixed line")
        row = colored_cells(paragraph["line"])
        if len(row) > WIDTH:
            raise ValueError(f"Fixed HELP line exceeds {WIDTH} cells: {paragraph!r}")
        yield row


def encode_cells(cells):
    encoded = []
    color = COLORS["white"]
    for (byte, next_color), run in groupby(cells):
        if next_color is not None and color != next_color:
            encoded.append(0x80 | next_color)
            color = next_color
        if byte == 32:
            count = sum(1 for _ in run)
            encoded.append(32 if count == 1 else 0x90 + count - 2)
        else:
            encoded.extend(byte for _ in run)
    return encoded + [0]


def encode_page(rows):
    return encode_cells(cell for row in rows for cell in (*row, (13, None)))


def emit_array(output, name, values, directive=".byte"):
    output.append(f"{name}:")
    for start in range(0, len(values), 16):
        output.append(f"    {directive} " + ",".join(map(str, values[start:start + 16])))


def emit_text(output, prefix, texts):
    emit_array(output, prefix, [f"{prefix}_{index}" for index in range(len(texts))], ".word")
    for index, data in enumerate(texts):
        emit_array(output, f"{prefix}_{index}", data)


def basic_index_rows():
    root = Path(__file__).resolve().parents[1]
    words = {"DA$", "ST", "TI", "TI$"}  # Named BASIC system variables.
    for name in ("token-base.tsv", "observed-r49.tsv", "sanctum-tokens.tsv"):
        for row in (root / "data" / name).read_text().splitlines()[1:]:
            _, keyword = row.split("\t")
            words.add(keyword.rstrip("("))
    names = sorted(words)
    column_width = 10
    columns = WIDTH // column_width
    if any(len(name) >= column_width for name in names):
        raise ValueError("BASIC keyword exceeds the HELP index column width")
    for start in range(0, len(names), columns):
        row = "".join(name.ljust(column_width) for name in names[start:start + columns])
        yield colored_cells(row.rstrip())


def compile_catalog(source):
    catalog = source["categories"]
    screen_title = printable(source["title"])
    controls = colored_cells(source["controls"])
    if not screen_title or not controls or len(screen_title) + len(controls) > 63:
        raise ValueError("Title and controls must fit the HELP screen")
    if tuple(category["id"] for category in catalog) != CATEGORIES:
        raise ValueError("Unexpected HELP category order or ID")
    categories, topics, pages, starts, counts, page_starts, page_counts = ([] for _ in range(7))
    for category in catalog:
        label = printable(category["label"])
        if not label:
            raise ValueError("Category label cannot be empty")
        categories.append([*label, 0])
        entries = category["topics"]
        if not 1 <= len(entries) <= 12:
            raise ValueError("Each category needs 1–12 topics")
        if category["id"] == "info" and len(entries) != 1:
            raise ValueError("INFO has one live-system topic")
        starts.append(len(topics))
        counts.append(len(entries))
        for topic in entries:
            title = printable(topic["title"])
            if not title or len(title) > MAX_TOPIC_LABEL:
                raise ValueError(f"Topic titles must be 1–{MAX_TOPIC_LABEL} cells")
            topics.append([*title, 0])
            page_starts.append(len(pages))
            entry_pages = []
            if "pages" in topic:
                for page in topic["pages"]:
                    rows = list(detail_rows(page))
                    if not 1 <= len(rows) <= PAGE_ROWS:
                        raise ValueError("Explicit HELP page must fit the detail pane")
                    entry_pages.append(encode_page(rows))
            else:
                lines = list(detail_rows(topic["text"]))
                if topic.get("index") == "basic":
                    lines.extend(basic_index_rows())
                entry_pages = [encode_page(lines[i:i + PAGE_ROWS]) for i in range(0, len(lines), PAGE_ROWS)]
            if category["id"] != "info" and not entry_pages:
                raise ValueError("HELP topic is empty")
            page_counts.append(len(entry_pages))
            pages.extend(entry_pages)
    if len(pages) > 128:
        raise ValueError("HELP page indices exceed the word lookup table")
    # Each label has a spare cell on either side for its focus markers.
    lengths = [len(label) + 1 for label in categories]
    gap, extra = divmod(WIDTH - sum(lengths), len(categories) - 1)
    if gap < 1:
        raise ValueError("HELP categories do not fit with their selection markers")
    columns = [1]
    for index, length in enumerate(lengths[:-1]):
        columns.append(columns[-1] + length + gap + (index < extra))

    output = ["; Generated by make-help.py. Edit the JSON catalog."]
    output.append(f"help_category_total = {len(CATEGORIES)}")
    emit_array(output, "help_title", [*screen_title, 0])
    emit_array(output, "help_controls", encode_cells(controls))
    emit_array(output, "help_tab_columns", columns)
    emit_array(output, "help_category_start", starts)
    emit_array(output, "help_category_count", counts)
    emit_array(output, "help_page_start", page_starts)
    emit_array(output, "help_page_count", page_counts)
    emit_text(output, "help_category_labels", categories)
    emit_text(output, "help_topic_labels", topics)
    emit_text(output, "help_page_text", pages)
    return "\n".join(output) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("catalog", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.write_text(ASM_HEADER + compile_catalog(json.loads(args.catalog.read_text(encoding="utf-8"))))
