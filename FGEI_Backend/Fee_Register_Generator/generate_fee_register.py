from __future__ import annotations

import os
from collections import defaultdict
from datetime import date
from pathlib import Path
from typing import Any

from dotenv import load_dotenv
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import inch
from reportlab.pdfgen import canvas
from supabase import create_client


BASE_DIR = Path(__file__).resolve().parent
OUTPUT_DIR = BASE_DIR / "output"
OUTPUT_PDF = OUTPUT_DIR / "Fee_Tracking_Register.pdf"

CLASS_ORDER = [
    "9th Boys", "9th Girls", "10th Boys", "10th Girls",
    "11th Boys", "11th Girls", "12th Boys", "12th Girls",
]
EXTRA_BLANK_ROWS = 7

# Values copied from the handwritten November 2026 register. Missing values
# were blank / left / on leave in that register, so they stay blank here.
NOVEMBER_2026_FEES: dict[str, dict[str, int]] = {
    "9th Boys": {
        "Ayan Zahid": 4500, "Fawad Siddique": 5500, "H M Umair Hassaan": 4500,
        "Hamza Aziz": 5000, "Haris Ahmad": 4500, "Hashir Naveed": 4500,
        "Junaid Haider": 4500, "Muhammad Abdullah": 4000, "Mouavia": 5500,
        "Muhammad Ali Raza": 4000, "Muhammad Ayan": 5000,
        "Muhammad Haris Sajjad": 4500, "Muhammad Hussain": 5000,
        "Muhammad Ibrahim": 5000, "Muhammad Ibrahim Raza": 4500,
        "Muhammad Kaif": 5000, "Muhammad Mujtaba": 4000,
        "Muhammad Rafi": 5500, "Muhammad Shaheer": 3500,
        "Muhammad Waleed Pre 9.": 4000, "Muhammad Wassi": 5000,
        "Saim Sadaqat": 5500, "Syed Ghayur Haider  Pre 9": 4000,
        "Talha Naeem": 4500, "Uzair": 5000, "Zulqurnain": 4000,
    },
    "9th Girls": {
        "Abrish Rauf": 4000, "Afeen Malik": 5500, "Anabia Mehmood": 4000,
        "Anaya Riffat Awan": 4500, "Anzala Fatima": 4500, "Arooj Shaukat": 4000,
        "Bisma Ehtisham": 3500, "Fatima Tuz Zahra": 5000, "Fiza Shahzad": 4500,
        "Hareem Fatima": 4000, "Kinzul Eman": 2000, "Minsa": 5500,
        "Saba Khanum Jaffari": 4500, "Zoha Behzad": 4500,
    },
    "10th Boys": {
        "Ahmad Nadeem": 5500, "Ahmed Hassan": 5500, "Ahmed Rizwan": 5500,
        "Asif Mehmood": 5500, "Husnain Ali": 5000, "Ibad Ameen": 5000,
        "Ibrahim Zahid": 3000, "Muhammad Abdullah": 5500,
        "Muhammad Abdullah Atiq": 5000, "Muhammad Abdullah Mushtaq": 2500,
        "Muhammad Awais": 5000, "Muhammad Eibad": 5000,
        "Muhammad Hassaan": 5000, "Muhammad Qasim": 5500,
        "Muhammad Saad": 5500, "Muhammad Taha": 4000,
        "Shaheer Khalid": 4000, "Talha Hashmi": 5000,
    },
    "10th Girls": {
        "Aiman": 5500, "Amna Bibi": 4500, "Amna Noor": 5500,
        "Arooj Fatima": 5500, "Ayesha Batool": 5500, "Eman Siddique": 5500,
        "Fareeha Hussain": 4500, "Kalsoom Bibi": 3500, "Kinza Irum Noor": 4000,
        "Mahnoor": 5500, "Marriyum": 3000, "Minahil Khan": 3500,
        "Muneeba": 4500, "Musferah Ehtisham": 4500, "Saiqa": 5500,
        "Sundas": 4500, "Tehreem Fatima": 3000, "Wajeeha": 3500,
        "Wania abbas": 4500,
    },
    "11th Boys": {
        "Abdul Moiz Ahmed": 6000, "Abdullah Yousafzai": 6000, "Adeem Gohar": 5000,
        "Ahmad Mukhtar": 5500, "Ahmer Malik": 5000, "Attiq -ur-Rehman": 6000,
        "Fahad Jameel": 6000, "Hammad Riaz": 3000, "Hassan Zahid": 4500,
        "Huzaifa Qasim": 2500, "Ibrahim Raja": 5500, "Muhammad Ali Jilani": 4000,
        "Muhammad bin Qasim": 2500, "Muhammad Hassan Zia": 6000,
        "Muhammad Ikram": 3000, "Muhammad Mazhar Khattak": 5000,
        "Muhammad Rauf Khan": 2000, "Muhammad Umar": 5000, "Mutarab Ali": 4000,
        "Muzzamal Asif": 3500, "Samiullah Asif": 6000, "Shaheer Irfan": 6000,
        "Talha Riaz": 4000, "Zaid Mukhtar": 5500,
    },
    "11th Girls": {
        "Afsheen Akhtar": 5000, "Aiman MAHMOOD": 4000, "Amna Zubair": 4500,
        "Ayesha Bashrat": 5000, "Fatima Sarfraz": 6000, "Maryam Riaz": 6000,
        "Minahil Fatima": 4000, "Nabira Naveed": 4000, "Rameen Fatima": 2000,
        "Sehrish Ishaq": 5500, "Shamayem": 5000, "Syeda Misbah Javed": 4500,
        "Tehreem Waleed": 4000, "Umama": 4000, "Wania": 5000,
        "Zainab Tariq": 4000,
    },
    "12th Boys": {
        "Abdul Hadi": 5000, "Ammar": 5000, "Farzad": 5000,
        "Kumail Hussain": 4000, "Muhammad Ayan": 5500,
        "Muhammad Talha": 5000, "Zohair": 4000,
    },
    "12th Girls": {
        "Abrish Fatima": 2000, "Faiza Naz": 4000, "Haleema": 5500,
        "Hifsa Naveed": 4000, "Imama Zubair": 2000, "Izza Sajjad": 6000,
        "Mashal Raheem": 2000, "Nozaira Fatima": 3000, "Sara Ali": 5000,
        "Sara Mirza": 4500, "Seerat Fatima": 4500, "Sofia Shoaib": 2000,
        "Syeda Zahra": 4000, "Tehreem Khalid": 4000, "Zumar asad": 4000,
    },
}


def _month_labels(today: date) -> list[str]:
    labels: list[str] = []
    for offset in (-1, 0, 1, 2):
        month_index = today.month - 1 + offset
        labels.append(date(today.year + month_index // 12, month_index % 12 + 1, 1).strftime("%b"))
    return labels


def _stream_label(subjects: list[str], class_name: str) -> str:
    values = {subject.strip().lower() for subject in subjects}
    if "comp" in values:
        return "FCS" if class_name.startswith(("11th", "12th")) else "Computer"
    if "bio" in values:
        return "Biology" if "math" in values else "Pre-Med"
    if "chem" in values and "math" in values:
        return "Pre-Eng"
    return "-"


def _load_env() -> None:
    for path in (BASE_DIR / ".env", BASE_DIR.parent / ".env"):
        if path.exists():
            load_dotenv(path)
            return


def _fetch_active_students() -> dict[str, list[dict[str, Any]]]:
    _load_env()
    url = os.getenv("SUPABASE_URL", "").strip()
    key = os.getenv("SUPABASE_SECRET_KEY", "").strip()
    if not url or not key:
        raise RuntimeError("SUPABASE_URL or SUPABASE_SECRET_KEY is missing.")

    client = create_client(url, key)
    batches = client.table("batches").select("id,name").execute().data
    students = client.table("students").select("name,batch_id,stream,default_fee").eq("is_archived", False).execute().data
    batch_names = {str(row["id"]): str(row["name"]) for row in batches}
    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for student in students:
        class_name = batch_names.get(str(student.get("batch_id")))
        if class_name in CLASS_ORDER:
            grouped[class_name].append(student)
    for rows in grouped.values():
        rows.sort(key=lambda row: str(row.get("name", "")).casefold())
    return grouped


def _center(pdf: canvas.Canvas, value: str, left: float, right: float, y: float, font: str, size: float) -> None:
    pdf.setFont(font, size)
    pdf.drawCentredString((left + right) / 2, y, value)


def _build_pdf(grouped: dict[str, list[dict[str, Any]]]) -> None:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    temporary = OUTPUT_DIR / ".Fee_Tracking_Register.tmp.pdf"
    if temporary.exists():
        temporary.unlink()

    today = date.today()
    months = _month_labels(today)
    page_width, page_height = A4
    margin = 0.2 * inch
    usable_width = page_width - 2 * margin
    pdf = canvas.Canvas(str(temporary), pagesize=A4, pageCompression=1)
    pdf.setTitle("Fee & Test Session Tracking Register")

    for class_name in CLASS_ORDER:
        rows = grouped.get(class_name, [])
        _center(pdf, "FGEIs Evening Coaching Classes Wah Cantt.", 0, page_width, page_height - margin - 14, "Helvetica-Bold", 14.5)
        _center(pdf, f"{class_name} - Fee & Test Session Tracking Register", 0, page_width, page_height - margin - 31, "Helvetica-Bold", 10.5)
        table_top, table_bottom = page_height - margin - 42, margin
        total_rows = len(rows) + EXTRA_BLANK_ROWS + 1
        row_height = (table_top - table_bottom) / total_rows
        body_size = min(10.5, max(8.2, row_height * 0.55))
        header_size = min(9.8, max(7.8, row_height * 0.56))

        serial, name, stream, test = 25, 178, 76, 68
        month = (usable_width - serial - name - stream - test) / 4
        widths = [serial, name, stream, test, month, month, month, month]
        xs = [margin]
        for width in widths:
            xs.append(xs[-1] + width)

        pdf.setFillColorRGB(1, 1, 1)
        pdf.rect(margin, table_bottom, usable_width, table_top - table_bottom, stroke=0, fill=1)
        pdf.setStrokeColorRGB(0, 0, 0)
        pdf.setFillColorRGB(0, 0, 0)
        for x in xs:
            pdf.line(x, table_bottom, x, table_top)
        for row in range(total_rows + 1):
            y = table_top - row * row_height
            pdf.setLineWidth(1.0 if row in {0, 1, total_rows} else 0.55)
            pdf.line(margin, y, margin + usable_width, y)

        headers = ["Sr.", "Student Name", "Stream", "Test Session", *months]
        header_y = table_top - row_height + (row_height - header_size) / 2 + 2
        for index, value in enumerate(headers):
            _center(pdf, value, xs[index], xs[index + 1], header_y, "Helvetica-Bold", header_size)

        for index, student in enumerate(rows, start=1):
            baseline = table_top - (index + 1) * row_height + (row_height - body_size) / 2 + 1.8
            _center(pdf, str(index), xs[0], xs[1], baseline, "Helvetica", body_size)
            pdf.setFont("Helvetica", body_size)
            pdf.drawString(xs[1] + 3, baseline, str(student.get("name", "")))
            subjects = student.get("stream") if isinstance(student.get("stream"), list) else []
            _center(pdf, _stream_label([str(item) for item in subjects], class_name), xs[2], xs[3], baseline, "Helvetica", body_size)
            # The supplied handwritten source is specifically November 2026.
            # On later runs, use the corrected fee stored in Supabase instead.
            if today.year == 2026 and today.month == 12:
                fee = NOVEMBER_2026_FEES.get(class_name, {}).get(
                    str(student.get("name", "")),
                    student.get("default_fee"),
                )
            else:
                fee = student.get("default_fee")
            if fee is not None:
                _center(pdf, f"{float(fee):,.0f}", xs[4], xs[5], baseline, "Helvetica", body_size)
        pdf.showPage()

    pdf.save()
    os.replace(temporary, OUTPUT_PDF)


def main() -> None:
    print("Fetching non-archived students from Supabase...")
    _build_pdf(_fetch_active_students())
    print(f"Done: {OUTPUT_PDF}")


if __name__ == "__main__":
    main()
