from copy import deepcopy
from pathlib import Path

from docx import Document
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.shared import Inches, Pt


BASE = Path(r"C:\Users\etohi\OneDrive\Documents\toju final version")
REPORT = BASE / "Project 1 Weather Effects Final Report.docx"


def set_run_font(run, size=None, bold=None):
    run.font.name = "Aptos"
    if size is not None:
        run.font.size = Pt(size)
    if bold is not None:
        run.bold = bold


document = Document(REPORT)

# Start the appendix on a fresh page so it does not interrupt the conclusion.
document.add_page_break()

heading = document.add_paragraph(style="Heading 1")
heading.alignment = WD_ALIGN_PARAGRAPH.LEFT
set_run_font(heading.add_run("Appendix decision tree outputs"), 15, True)

intro = document.add_paragraph()
intro.alignment = WD_ALIGN_PARAGRAPH.LEFT
set_run_font(
    intro.add_run(
        "These charts show the shallow decision trees fitted separately for the three products. "
        "They are supporting model outputs. The linear regressions remain the main source of the "
        "weather conclusions because their coefficients can be interpreted directly."
    ),
    10.5,
)

trees = [
    ("Appendix A Product 5 decision tree", "decision_tree_product_5.png"),
    ("Appendix B Product 9 decision tree", "decision_tree_product_9.png"),
    ("Appendix C Product 45 decision tree", "decision_tree_product_45.png"),
]

for position, (caption, filename) in enumerate(trees):
    if position:
        document.add_page_break()
    title = document.add_paragraph()
    title.alignment = WD_ALIGN_PARAGRAPH.LEFT
    set_run_font(title.add_run(caption), 11, True)

    image_paragraph = document.add_paragraph()
    image_paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
    image_paragraph.add_run().add_picture(str(BASE / filename), width=Inches(6.1))

    note = document.add_paragraph()
    note.alignment = WD_ALIGN_PARAGRAPH.LEFT
    set_run_font(
        note.add_run(
            "The tree is included as supporting evidence for the separate product analysis. "
            "Feature-importance results and test-set performance are reported in the main report."
        ),
        9.5,
    )

document.save(REPORT)
print(REPORT)
