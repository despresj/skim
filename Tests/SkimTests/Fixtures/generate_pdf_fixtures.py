#!/usr/bin/env python3
"""Generate Skim's small, deterministic PDF extraction fixture corpus.

Dependencies:
    python -m pip install reportlab pypdf pillow

The checked-in PDFs are the test inputs. This generator is deliberately kept
beside them so a fixture's visual intent is reviewable and reproducible without
using a network service or uploading document content.
"""

from __future__ import annotations

import hashlib
import io
import shutil
import tempfile
from pathlib import Path

import reportlab
from PIL import Image, ImageDraw, ImageFont
from pypdf import PdfReader, PdfWriter
from pypdf.generic import ArrayObject, ByteStringObject
from reportlab.lib.colors import Color, HexColor, black, white
from reportlab.lib.pagesizes import letter
from reportlab.lib.utils import ImageReader
from reportlab.pdfgen import canvas


PAGE_WIDTH, PAGE_HEIGHT = letter
FIXTURE_DIR = Path(__file__).resolve().parent / "PDFs"
PASSWORD = "skim-humanity"
EXPECTED_FILES = (
    "single_column_outline.pdf",
    "two_column.pdf",
    "repeated_headers_footers.pdf",
    "soft_hyphen_wraps.pdf",
    "image_only_scan.pdf",
    "mixed_embedded_scan.pdf",
    "complex_layout.pdf",
    "encrypted_password.pdf",
)


def new_canvas(path: Path, title: str) -> canvas.Canvas:
    pdf = canvas.Canvas(
        str(path),
        pagesize=letter,
        pageCompression=1,
        invariant=1,
    )
    pdf.setTitle(title)
    pdf.setAuthor("Skim Fixture Lab")
    pdf.setSubject("Local-only deterministic PDF import fixture")
    pdf.setCreator("Skim PDF fixture generator")
    pdf.setKeywords("skim,pdf,fixture,local-only")
    return pdf


def draw_page_number(pdf: canvas.Canvas, number: int) -> None:
    pdf.setFillColor(HexColor("#6B6B66"))
    pdf.setFont("Helvetica", 9)
    pdf.drawCentredString(PAGE_WIDTH / 2, 28, str(number))
    pdf.setFillColor(black)


def draw_paragraph_lines(
    pdf: canvas.Canvas,
    lines: list[str],
    *,
    x: float = 72,
    y: float = 680,
    leading: float = 18,
    font_size: float = 12,
) -> None:
    pdf.setFont("Helvetica", font_size)
    for line in lines:
        pdf.drawString(x, y, line)
        y -= leading


def make_single_column_outline(path: Path) -> None:
    pdf = new_canvas(path, "The Shared Horizon")
    pdf.bookmarkPage("chapter-one")
    pdf.addOutlineEntry("Chapter One: Attention", "chapter-one", level=0)
    pdf.setFont("Helvetica-Bold", 24)
    pdf.drawString(72, 724, "Chapter One: Attention")
    draw_paragraph_lines(
        pdf,
        [
            "Careful reading is a form of respect for another person's thought.",
            "A humane reader keeps the source nearby and uncertainty visible.",
            "Skim should help attention move quickly without pretending certainty.",
            "Every extracted sentence on this page has embedded text geometry.",
        ],
    )
    draw_page_number(pdf, 1)
    pdf.showPage()

    pdf.bookmarkPage("chapter-two")
    pdf.addOutlineEntry("Chapter Two: Understanding", "chapter-two", level=0)
    pdf.setFont("Helvetica-Bold", 24)
    pdf.drawString(72, 724, "Chapter Two: Understanding")
    draw_paragraph_lines(
        pdf,
        [
            "Understanding improves when people can compare a reading with its source.",
            "Corrections should remain reversible, local, and connected to provenance.",
            "This second chapter verifies page metadata and authored bookmarks.",
        ],
    )
    draw_page_number(pdf, 2)
    pdf.save()


def make_two_column(path: Path) -> None:
    pdf = new_canvas(path, "Two Paths Through One Page")
    pdf.setFont("Helvetica-Bold", 22)
    pdf.drawString(54, 738, "Two Paths Through One Page")
    pdf.setStrokeColor(HexColor("#D7D7D0"))
    pdf.line(PAGE_WIDTH / 2, 110, PAGE_WIDTH / 2, 710)

    left = [
        "LEFT COLUMN",
        "Left idea one begins with patient observation.",
        "Left idea two keeps related evidence together.",
        "Left idea three completes before the right side.",
    ]
    right = [
        "RIGHT COLUMN",
        "Right idea one follows the complete left column.",
        "Right idea two tests geometric reading order.",
        "Right idea three closes the paired discussion.",
    ]
    for x, lines in ((54, left), (324, right)):
        y = 684
        for index, line in enumerate(lines):
            pdf.setFont("Helvetica-Bold" if index == 0 else "Helvetica", 11 if index else 12)
            pdf.drawString(x, y, line)
            y -= 32 if index == 0 else 24
    draw_page_number(pdf, 1)
    pdf.save()


def make_repeated_headers_footers(path: Path) -> None:
    pdf = new_canvas(path, "Repeated Running Matter")
    bodies = (
        "The first page contains unique evidence about accessible reading.",
        "The second page contains unique evidence about private processing.",
        "The third page contains unique evidence about honest confidence.",
    )
    for page_number, body in enumerate(bodies, start=1):
        pdf.setFillColor(HexColor("#5A5A55"))
        pdf.setFont("Helvetica-Bold", 10)
        pdf.drawString(54, 760, "SKIM RESEARCH NOTE - HUMAN ATTENTION")
        pdf.setStrokeColor(HexColor("#C9C9C2"))
        pdf.line(54, 750, PAGE_WIDTH - 54, 750)
        pdf.setFillColor(black)
        pdf.setFont("Helvetica-Bold", 20)
        pdf.drawString(72, 680, f"Finding {page_number}")
        draw_paragraph_lines(
            pdf,
            [
                body,
                "The repeated header and changing page number are not reading content.",
                "Both remain visible in Proof so the reader can reverse any exclusion.",
            ],
            y=636,
        )
        pdf.setFillColor(HexColor("#5A5A55"))
        pdf.setFont("Helvetica", 9)
        pdf.drawCentredString(PAGE_WIDTH / 2, 30, f"PAGE {page_number}")
        pdf.setFillColor(black)
        if page_number != len(bodies):
            pdf.showPage()
    pdf.save()


def make_soft_hyphen_wraps(path: Path) -> None:
    pdf = new_canvas(path, "Conservative Line Repair")
    pdf.setFont("Helvetica-Bold", 22)
    pdf.drawString(72, 724, "Conservative Line Repair")
    draw_paragraph_lines(
        pdf,
        [
            "Reliable parsing protects inter-",
            "national research while retaining the original source lines.",
            "An ordinary wrapped sentence should",
            "continue with one space and no missing words.",
            "A sentence-ending line remains separate when layout signals a new thought.",
            "Reviewers can always compare the repaired text against this page.",
        ],
        y=674,
        leading=19,
    )
    draw_page_number(pdf, 1)
    pdf.save()


def raster_page(lines: list[str], *, heading: str) -> Image.Image:
    scale = 2.5
    width = int(PAGE_WIDTH * scale)
    height = int(PAGE_HEIGHT * scale)
    image = Image.new("RGB", (width, height), "#F7F6F1")
    draw = ImageDraw.Draw(image)
    font_root = Path(reportlab.__file__).resolve().parent / "fonts"
    body_font = ImageFont.truetype(str(font_root / "Vera.ttf"), 29)
    heading_font = ImageFont.truetype(str(font_root / "VeraBd.ttf"), 48)

    margin = 145
    draw.rectangle((72, 72, width - 72, height - 72), outline="#B7B4AA", width=3)
    draw.text((margin, 170), heading, font=heading_font, fill="#161614")
    y = 280
    for line in lines:
        draw.text((margin, y), line, font=body_font, fill="#242420")
        y += 62
    draw.line((margin, y + 18, width - margin, y + 18), fill="#B7B4AA", width=2)
    draw.text(
        (margin, y + 48),
        "Raster-only source: no hidden text layer.",
        font=body_font,
        fill="#4A4944",
    )
    return image


def draw_raster_page(pdf: canvas.Canvas, image: Image.Image) -> None:
    image_bytes = io.BytesIO()
    image.save(image_bytes, format="PNG", optimize=False, compress_level=9)
    image_bytes.seek(0)
    pdf.drawImage(
        ImageReader(image_bytes),
        0,
        0,
        width=PAGE_WIDTH,
        height=PAGE_HEIGHT,
        preserveAspectRatio=False,
        mask="auto",
    )


def make_image_only_scan(path: Path) -> None:
    pdf = new_canvas(path, "Image Only Scan")
    image = raster_page(
        [
            "This page exists only as pixels.",
            "On-device Vision OCR should recover these words.",
            "No API key or network connection is required.",
            "The proof view must show lower-confidence provenance.",
        ],
        heading="IMAGE ONLY SCAN",
    )
    draw_raster_page(pdf, image)
    pdf.save()


def make_mixed_embedded_scan(path: Path) -> None:
    pdf = new_canvas(path, "Mixed Text and Scan")
    pdf.setFont("Helvetica-Bold", 22)
    pdf.drawString(72, 724, "Page One: Embedded Text")
    draw_paragraph_lines(
        pdf,
        [
            "This first page carries selectable text and precise word geometry.",
            "The importer should prefer it instead of performing unnecessary OCR.",
            "The next page deliberately switches to a raster-only scan.",
        ],
    )
    draw_page_number(pdf, 1)
    pdf.showPage()

    image = raster_page(
        [
            "This second page is a photographed handout simulation.",
            "Mixed documents need extraction decisions one page at a time.",
            "The final read should contain content from both source methods.",
        ],
        heading="PAGE TWO: SCANNED TEXT",
    )
    draw_raster_page(pdf, image)
    # A real hybrid page: the publisher retained a precise selectable heading
    # over a rasterized body. The importer must keep this embedded title while
    # using on-device OCR only for the non-overlapping scanned content.
    hidden_title = pdf.beginText(58, 705)
    hidden_title.setFont("Helvetica-Bold", 19)
    hidden_title.setTextRenderMode(3)
    hidden_title.textLine("PAGE TWO: SCANNED TEXT")
    pdf.drawText(hidden_title)
    pdf.save()


def make_complex_layout(path: Path) -> None:
    pdf = new_canvas(path, "Complex Scientific Layout")
    pdf.setFont("Helvetica-Bold", 21)
    pdf.drawString(54, 744, "Complex Scientific Layout")

    pdf.setFont("Helvetica-Bold", 12)
    pdf.drawString(54, 704, "TABLE 1. COMMUNITY OUTCOMES")
    table_x, table_y = 54, 600
    column_widths = (180, 110, 110)
    # Tight, monospaced rows are intentional: PDFKit exposes each row as one
    # source line whose repeated wide gaps can be recognized as a table.
    row_height = 21
    rows = (
        ("Measure", "Before", "After"),
        ("Reading access", "64 percent", "91 percent"),
        ("Source confidence", "58 percent", "88 percent"),
        ("Unresolved flags", "23", "4"),
    )
    total_width = sum(column_widths)
    for row_index in range(len(rows) + 1):
        y = table_y + row_index * row_height
        pdf.line(table_x, y, table_x + total_width, y)
    x = table_x
    pdf.line(x, table_y, x, table_y + len(rows) * row_height)
    for width in column_widths:
        x += width
        pdf.line(x, table_y, x, table_y + len(rows) * row_height)
    for display_row, values in enumerate(reversed(rows)):
        y = table_y + display_row * row_height + 11
        pdf.setFont("Courier-Bold" if display_row == len(rows) - 1 else "Courier", 10)
        pdf.drawString(
            table_x + 8,
            y,
            f"{values[0]:<30}{values[1]:<18}{values[2]}",
        )

    pdf.setFont("Helvetica-Bold", 12)
    pdf.drawString(54, 558, "EQUATION 1")
    pdf.setFont("Courier", 13)
    pdf.drawString(72, 528, "E = m*c^2 + sum(i=1..n)")

    figure_x, figure_y, figure_w, figure_h = 54, 214, 400, 220
    pdf.setFillColor(HexColor("#F2F1EC"))
    pdf.roundRect(figure_x, figure_y, figure_w, figure_h, 8, fill=1, stroke=0)
    pdf.setStrokeColor(HexColor("#55554F"))
    pdf.line(94, 254, 94, 394)
    pdf.line(94, 254, 418, 254)
    pdf.setStrokeColor(HexColor("#2B6F6A"))
    pdf.setLineWidth(4)
    points = ((106, 278), (180, 300), (258, 334), (336, 360), (406, 390))
    for start, end in zip(points, points[1:]):
        pdf.line(start[0], start[1], end[0], end[1])
    pdf.setFillColor(HexColor("#2B6F6A"))
    for x, y in points:
        pdf.circle(x, y, 5, fill=1, stroke=0)
    pdf.setFillColor(black)
    pdf.setFont("Helvetica", 9)
    pdf.drawString(102, 238, "proof iterations")
    pdf.saveState()
    pdf.translate(74, 286)
    pdf.rotate(90)
    pdf.drawString(0, 0, "reader confidence")
    pdf.restoreState()
    pdf.setFont("Helvetica-Bold", 11)
    pdf.drawString(54, 186, "Figure 1. Confidence rises as source-linked corrections accumulate.")
    pdf.setFont("Helvetica", 10)
    pdf.drawString(54, 164, "Complex regions should stay visibly linked to their original PDF placement.")
    draw_page_number(pdf, 1)
    pdf.save()


def make_encrypted_password(path: Path, work_dir: Path) -> None:
    plain_path = work_dir / "encrypted_password.source"
    pdf = new_canvas(plain_path, "Protected Knowledge")
    pdf.setFont("Helvetica-Bold", 22)
    pdf.drawString(72, 724, "Protected Knowledge")
    draw_paragraph_lines(
        pdf,
        [
            "This fixture is encrypted with the user password skim-humanity.",
            "A wrong password must fail without exposing or uploading the document.",
            "A correct password should unlock local text extraction and provenance.",
        ],
    )
    draw_page_number(pdf, 1)
    pdf.save()

    reader = PdfReader(str(plain_path))
    writer = PdfWriter()
    writer.clone_document_from_reader(reader)
    fixed_identifier = ByteStringObject(hashlib.md5(b"skim-encrypted-fixture").digest())
    writer._ID = ArrayObject((fixed_identifier, fixed_identifier))  # deterministic fixture ID
    writer.encrypt(
        PASSWORD,
        owner_password="skim-fixture-owner",
        # RC4-128 avoids a random per-object IV, keeping this fixture byte-for-byte
        # reproducible while still exercising PDFKit's password-unlock path.
        algorithm="RC4-128",
    )
    with path.open("wb") as stream:
        writer.write(stream)


def validate(directory: Path) -> None:
    actual = tuple(sorted(path.name for path in directory.glob("*.pdf")))
    expected = tuple(sorted(EXPECTED_FILES))
    if actual != expected:
        raise RuntimeError(f"Expected exactly {expected}; generated {actual}")

    page_counts = {
        "single_column_outline.pdf": 2,
        "two_column.pdf": 1,
        "repeated_headers_footers.pdf": 3,
        "soft_hyphen_wraps.pdf": 1,
        "image_only_scan.pdf": 1,
        "mixed_embedded_scan.pdf": 2,
        "complex_layout.pdf": 1,
        "encrypted_password.pdf": 1,
    }
    for name, page_count in page_counts.items():
        reader = PdfReader(str(directory / name))
        if name == "encrypted_password.pdf":
            if not reader.is_encrypted or reader.decrypt(PASSWORD) == 0:
                raise RuntimeError("Encrypted fixture did not accept its documented password")
        if len(reader.pages) != page_count:
            raise RuntimeError(f"{name} has {len(reader.pages)} pages, expected {page_count}")

    outline_reader = PdfReader(str(directory / "single_column_outline.pdf"))
    outline_titles = [item.title for item in outline_reader.outline]
    if outline_titles != ["Chapter One: Attention", "Chapter Two: Understanding"]:
        raise RuntimeError(f"Unexpected outline: {outline_titles}")

    image_reader = PdfReader(str(directory / "image_only_scan.pdf"))
    if (image_reader.pages[0].extract_text() or "").strip():
        raise RuntimeError("Image-only fixture unexpectedly contains embedded text")

    mixed_reader = PdfReader(str(directory / "mixed_embedded_scan.pdf"))
    if "Embedded Text" not in (mixed_reader.pages[0].extract_text() or ""):
        raise RuntimeError("Mixed fixture page 1 lost its embedded text")
    mixed_page_two_text = (mixed_reader.pages[1].extract_text() or "").strip()
    if mixed_page_two_text != "PAGE TWO: SCANNED TEXT":
        raise RuntimeError(
            "Mixed fixture page 2 should expose only its hybrid embedded heading; "
            f"received {mixed_page_two_text!r}"
        )


def generate() -> None:
    FIXTURE_DIR.mkdir(parents=True, exist_ok=True)
    unexpected = sorted(path.name for path in FIXTURE_DIR.glob("*.pdf") if path.name not in EXPECTED_FILES)
    if unexpected:
        raise RuntimeError(f"Refusing to remove unexpected fixture PDFs: {unexpected}")

    with tempfile.TemporaryDirectory(prefix="skim-pdf-fixtures-", dir=FIXTURE_DIR.parent) as temp:
        stage = Path(temp)
        make_single_column_outline(stage / "single_column_outline.pdf")
        make_two_column(stage / "two_column.pdf")
        make_repeated_headers_footers(stage / "repeated_headers_footers.pdf")
        make_soft_hyphen_wraps(stage / "soft_hyphen_wraps.pdf")
        make_image_only_scan(stage / "image_only_scan.pdf")
        make_mixed_embedded_scan(stage / "mixed_embedded_scan.pdf")
        make_complex_layout(stage / "complex_layout.pdf")
        make_encrypted_password(stage / "encrypted_password.pdf", stage)
        validate(stage)

        for name in EXPECTED_FILES:
            shutil.copyfile(stage / name, FIXTURE_DIR / name)

    validate(FIXTURE_DIR)
    for name in EXPECTED_FILES:
        data = (FIXTURE_DIR / name).read_bytes()
        print(f"{hashlib.sha256(data).hexdigest()}  {name}")


if __name__ == "__main__":
    generate()
