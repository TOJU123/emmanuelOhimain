from pathlib import Path
from docx import Document
from docx.shared import Inches, Pt, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_CELL_VERTICAL_ALIGNMENT
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
import csv

ROOT = Path(r"C:\Users\etohi\Documents\Codex\2026-09-08\review-the-latest-business-or-project\absolute_best_submission\final_submission")
OUT = ROOT / "outputs"
REPORT = ROOT / "Project 1 Weather Effects Final Report.docx"

def read_csv(name):
    with open(OUT / name, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))

top = read_csv("top_products.csv")
data_summary = read_csv("data_summary.csv")
outliers = read_csv("outlier_summary.csv")
metrics = read_csv("model_metrics.csv")
coeffs = read_csv("linear_coefficients.csv")
importance = read_csv("tree_importance.csv")

doc = Document()
section = doc.sections[0]
section.top_margin = Inches(0.65)
section.bottom_margin = Inches(0.65)
section.left_margin = Inches(0.75)
section.right_margin = Inches(0.75)

styles = doc.styles
styles["Normal"].font.name = "Aptos"
styles["Normal"]._element.rPr.rFonts.set(qn("w:ascii"), "Aptos")
styles["Normal"]._element.rPr.rFonts.set(qn("w:hAnsi"), "Aptos")
styles["Normal"].font.size = Pt(10.5)
styles["Normal"].paragraph_format.space_after = Pt(6)
for style_name, size in [("Title", 22), ("Heading 1", 15), ("Heading 2", 12)]:
    st = styles[style_name]
    st.font.name = "Aptos Display"
    st._element.rPr.rFonts.set(qn("w:ascii"), "Aptos Display")
    st._element.rPr.rFonts.set(qn("w:hAnsi"), "Aptos Display")
    st.font.size = Pt(size)
    st.font.color.rgb = RGBColor(0, 0, 0)

def shade(cell, fill):
    tcPr = cell._tc.get_or_add_tcPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:fill"), fill)
    tcPr.append(shd)

def set_cell_text(cell, text, bold=False, color=None, size=8.5):
    cell.text = ""
    p = cell.paragraphs[0]
    p.paragraph_format.space_after = Pt(0)
    run = p.add_run(str(text))
    run.bold = bold
    run.font.size = Pt(size)
    if color:
        run.font.color.rgb = RGBColor(*color)
    cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.CENTER

def add_table(headers, rows, widths=None):
    table = doc.add_table(rows=1, cols=len(headers))
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    table.style = "Table Grid"
    for i, h in enumerate(headers):
        set_cell_text(table.rows[0].cells[i], h, bold=True, color=(255, 255, 255), size=8.5)
        shade(table.rows[0].cells[i], "1F4E78")
        if widths:
            table.rows[0].cells[i].width = Inches(widths[i])
    for r, row in enumerate(rows):
        cells = table.add_row().cells
        for i, value in enumerate(row):
            set_cell_text(cells[i], value)
            if r % 2 == 1:
                shade(cells[i], "EAF2F8")
            if widths:
                cells[i].width = Inches(widths[i])
    doc.add_paragraph().paragraph_format.space_after = Pt(2)
    return table

def para(text, bold_lead=None):
    p = doc.add_paragraph()
    if bold_lead and text.startswith(bold_lead):
        r = p.add_run(bold_lead)
        r.bold = True
        p.add_run(text[len(bold_lead):])
    else:
        p.add_run(text)
    return p

def add_figure(filename, caption, width=6.6):
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.add_run().add_picture(str(OUT / filename), width=Inches(width))
    c = doc.add_paragraph()
    c.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = c.add_run(caption)
    run.italic = True
    run.font.size = Pt(9)

# Title
p = doc.add_paragraph(style="Title")
p.alignment = WD_ALIGN_PARAGRAPH.CENTER
p.add_run("Weather effects on product sales")
p = doc.add_paragraph()
p.alignment = WD_ALIGN_PARAGRAPH.CENTER
r = p.add_run("IT Career Switch Data Science Project 1 final revised report")
r.italic = True
r.font.size = Pt(11)

doc.add_heading("Executive summary", level=1)
para("This analysis tests how temperature, precipitation, wind speed and recorded rain relate to sales of the three highest-selling products. The analysis uses one record per store-product-day. Sales therefore mean units sold by one store for one product on one day, not total chain sales.")
para("The models found statistically reliable weather associations, but their explanatory power was very low. Weather alone does not predict daily sales well. The results are best used as small planning signals, alongside stock, promotions, seasonality and local demand information.")
para("The revised work corrects the earlier approach by retaining blank codesum records, using a dynamic top-product query, adding outlier checks, producing a readable tree, saving audit outputs, using the test set, and replacing the mixed-units coefficient chart with separate weather charts.")

doc.add_heading("Data preparation and SQL tasks", level=1)
para("The SQLite database contains sales, a store-to-weather-station key, and weather observations. SQL was used to identify the top three products, link every store to its local weather station, and then match the same date at that station.")
add_table(
    ["Product", "Total units sold"],
    [[f"Product {r['item_nbr']}", f"{int(float(r['total_units'])):,}"] for r in top],
    [2.2, 2.0]
)
para("The product IDs are not typed into the sales-weather query. The script first finds the three leading products, turns that result into the filter, and then joins the required tables. This makes the code repeatable if the source data changes.")
para("Task 3 was also completed dynamically. The highest-selling product, Product 45, was selected from the SQL result. The script saves its daily total units and average temperature in daily_sales_temperature.csv. For example, on 1 January 2012, Product 45 sold 1,363 units across stores and the average linked temperature was 45.1 F.")

doc.add_heading("Cleaning and feature creation", level=1)
para("A reproducible weather audit is saved as weather_value_audit.csv. It found no T, M or blank special values in the numerical fields used by the models. There were missing values in temperature, precipitation and wind speed, so rows missing one of those required continuous measures were excluded. Mean imputation was not used. This avoids creating artificial repeated weather values and avoids using future data to fill training data.")
para("Codesum needs different treatment. The weather data has 11,051 blank codesum values. According to the supplied data description, codesum records significant weather events. A blank code therefore means no significant event was coded, not that all weather information is missing. In the joined sales-weather records, 69,423 rows had a blank codesum and were retained. Removing them would have removed more than half of the joined observations and would have changed the sample without a sound reason.")
para("A reported-rain feature was created as TRUE only when codesum contains RA or DZ. Blank codesum records are FALSE for this feature because no rain or drizzle event was recorded. This is a recorded-weather indicator, not proof that every FALSE day was completely dry. Snowfall was not modelled because it has 7,224 missing source values and is outside the main question. Codesum is used rather than ignored because it creates the reported-rain feature.")
add_table(
    ["Split", "Raw rows", "Rows used", "Removed for missing continuous weather"],
    [[r["split"], f"{int(r['raw_rows']):,}", f"{int(r['clean_rows']):,}",
      f"{int(r['removed_for_missing_continuous_weather']):,}"] for r in data_summary],
    [1.1, 1.1, 1.1, 2.8]
)
para("The dates were split in time order: 70% training, 15% validation and 15% test. Splitting before cleaning prevents information from later dates affecting training decisions. Weekend was created as a control feature because shopping behaviour may differ on Saturdays and Sundays; it is not presented as weather.")

doc.add_heading("Outliers and valid zero sales", level=2)
para("Zero sales are common and valid: they represent a store-product-day with no sale, not a missing value. They were retained. Very high sales were flagged, not removed, using each product's 99th-percentile cutoff calculated from training data only. This keeps genuine high-demand days in the analysis while making their scale visible.")
add_table(
    ["Product", "Zero sales", "Zero sales percent", "Flagged high sales", "99th percentile cutoff"],
    [[f"Product {r['item_nbr']}", f"{int(r['zero_sales_rows']):,}", r["zero_sales_percent"] + "%",
      f"{int(r['high_sales_rows']):,}", r["upper_99th_percentile"]] for r in outliers],
    [1.1, 1.1, 1.25, 1.2, 1.5]
)
para("The scatterplots display only 0 to 200 units on the y-axis so normal sales are readable, but the fitted lines use all records. This display limit is not a deletion rule.")

doc.add_heading("Why the model features were used", level=2)
add_table(
    ["Feature", "Reason for inclusion"],
    [
        ["Average temperature", "Temperature may affect travel, comfort and seasonal product demand. A one-degree change can have a different relationship for each product."],
        ["Precipitation amount", "Measures the amount of rainfall. It may affect the ease of travelling to a store, but its coefficient is interpreted only in its own unit: one inch."],
        ["Average wind speed", "Wind may affect travel and outdoor activity. It is measured in miles per hour and is examined separately for every product."],
        ["Reported rain or drizzle", "Captures a coded RA or DZ event. It tests whether sales differ on days with a recorded rain event after controlling for the other model variables."],
        ["Weekend", "A calendar control. It separates regular weekend shopping behaviour from the weather associations."]
    ],
    [1.55, 5.55]
)

doc.add_heading("Models and evaluation", level=1)
para("Separate linear regressions were fitted for Products 45, 9 and 5. This allows every product to have its own weather coefficients. A shallow decision tree was also fitted for each product with ten-fold cross-validation and a maximum depth of two. The limit keeps each tree readable. Trees are diagnostic; they are not used for recommendations when their validation or test performance is weak.")
para("Validation results were used for the first comparison. The test set was held back until the final check. RMSE and MAE are average prediction errors in units sold per store per day; smaller is better. R-squared shows how much variation the model explains. Values near zero, and especially negative test values, mean weather alone explains very little of daily sales variation.")
metric_rows = []
for product in ["Product 45", "Product 9", "Product 5"]:
    for dataset in ["Validation", "Test"]:
        for m in [x for x in metrics if x["product"] == product and x["dataset"] == dataset]:
            metric_rows.append([product, dataset, m["model"], f"{float(m['RMSE']):.2f}",
                                f"{float(m['MAE']):.2f}", f"{float(m['R_squared']):.3f}"])
add_table(
    ["Product", "Set", "Model", "RMSE", "MAE", "R squared"],
    metric_rows,
    [0.9, 0.85, 1.55, 0.7, 0.7, 0.8]
)
para("The linear model is the primary explanatory model because it provides clear per-product coefficients and its test results are at least as stable as the trees. Product 45's tree had the lowest validation RMSE, but its test R-squared was negative and its test RMSE was worse than linear regression. It is therefore not used as support for a Product 45 business claim.")

doc.add_heading("Linear-regression interpretation", level=1)
para("The following estimates are adjusted associations: each one describes the estimated change in average units sold per store per day while the other variables stay the same. A statistically reliable effect has p less than 0.05. The intercept is not interpreted because it represents an unrealistic situation where all weather measures are zero.")
coef_rows = []
order = ["tavg", "preciptotal", "avgspeed", "is_reported_rainTRUE", "is_weekendTRUE"]
labels = {
    "tavg": "Temperature, per 1 F",
    "preciptotal": "Precipitation, per 1 inch",
    "avgspeed": "Wind speed, per 1 mph",
    "is_reported_rainTRUE": "Rain or drizzle reported",
    "is_weekendTRUE": "Weekend control"
}
for product in ["Product 45", "Product 9", "Product 5"]:
    for var in order:
        m = next(x for x in coeffs if x["product"] == product and x["variable"] == var)
        reliable = "Yes" if m["statistically_reliable"].lower() == "true" else "No"
        coef_rows.append([product, labels[var], f"{float(m['Estimate']):+.3f}",
                          f"{float(m['p_value']):.4g}", reliable])
add_table(
    ["Product", "Variable", "Estimated change in units", "p value", "Reliable"],
    coef_rows,
    [0.85, 2.15, 1.45, 0.8, 0.65]
)
para("For Product 45, a one-degree F increase is associated with 0.178 fewer units, one extra mph of wind with 0.778 more units, and a recorded rain or drizzle event with 6.876 fewer units. A one-inch increase in precipitation is associated with 3.318 fewer units. All four weather estimates are statistically reliable.")
para("For Product 9, a one-degree F increase is associated with 0.089 fewer units, one extra mph of wind with 0.439 more units, and recorded rain or drizzle with 2.635 fewer units. These three effects are statistically reliable. The precipitation estimate is not statistically reliable, so no sales conclusion is drawn from it.")
para("For Product 5, a one-degree F increase is associated with 0.053 more units, one extra mph of wind with 0.644 more units, and recorded rain or drizzle with 3.573 fewer units. These effects are statistically reliable. The precipitation estimate is not statistically reliable and is not interpreted as a real sales effect.")
para("The weekend coefficients are positive for all three products, from 6.161 to 7.603 units. They help control for normal shopping timing but are not weather findings.")

doc.add_heading("Decision trees and feature importance", level=2)
para("The shallow trees are much easier to inspect than the earlier large Product 45 tree. Product 5 and Product 9 rank weekend and wind speed most highly in their trees; Product 45 splits first on temperature. Tree importance is a relative score within a tree, not a sales-unit coefficient, so it should not be compared directly with linear regression estimates.")
importance_rows = []
for product in ["Product 45", "Product 9", "Product 5"]:
    items = [x for x in importance if x["product"] == product and x["feature"]]
    for x in items:
        importance_rows.append([product, x["feature"], f"{float(x['importance']):,.0f}"])
add_table(["Product", "Feature used by tree", "Relative importance"], importance_rows,
          [1.1, 2.5, 1.4])
add_figure("decision_tree_product_45.png",
           "Figure 1. Product 45 shallow pruned decision tree. It is readable, but its negative test R-squared means it is not used as primary business evidence.", 6.3)

doc.add_heading("Weather visuals", level=1)
para("The three charts use the same product order: Product 45, Product 9 and Product 5. Each chart focuses on one weather measure, so it does not place incompatible units on a shared coefficient axis.")
add_figure("temperature_sales_by_product.png",
           "Figure 2. Temperature and sales. The fitted lines use all data; the visible y-axis is limited to 0 to 200 units only to make typical observations readable.")
add_figure("recorded_rain_sales_by_product.png",
           "Figure 3. Average sales by recorded rain status. A reported rain day contains RA or DZ. A day without a reported rain code is not assumed to be completely dry.")
add_figure("wind_speed_sales_by_product.png",
           "Figure 4. Wind speed and sales. Wind speed is measured in mph; the fitted lines use all observations.")

doc.add_heading("Product findings and recommendations", level=1)
para("Product 5. The clearest weather result is a fall of 3.573 units on a day with reported rain or drizzle, while wind has a reliable positive association of 0.644 units per mph. Wind is also one of the two strongest features in the Product 5 tree. Because validation and test R-squared are weak, this is a small planning signal rather than a demand forecast. Use local rain forecasts to avoid over-ordering Product 5, and track whether the positive wind pattern repeats in future store-level data before changing stock levels.")
para("Product 9. Reported rain or drizzle has the largest reliable binary weather association, at 2.635 fewer units per store per day. Higher temperature and higher wind speed have smaller, opposite-direction associations: -0.089 units per F and +0.439 units per mph. Precipitation amount was not reliable. Use rain as a cautious short-term adjustment signal and monitor wind and temperature rather than making large inventory changes.")
para("Product 45. Recorded rain has the largest reliable weather association, at 6.876 fewer units per store per day. Temperature is also negative, at 0.178 fewer units per F, and the shallow tree uses temperature at its first split. However, the tree does not generalise well on the test set, so the linear model is the safer evidence. Trial a small rain-day reduction for Product 45 in a limited set of stores, compare it with normal replenishment, and keep a record of promotion and stock availability before scaling.")
para("Across all products, wind has a small positive linear association. This may reflect seasonal or local patterns rather than wind causing demand. It should be monitored, not treated as a reason to stock more immediately. The weekend effect is operational rather than weather-related: all products sell more on weekends, so it can support staffing and replenishment planning separately from the weather recommendations.")

doc.add_heading("Conclusion", level=1)
para("Weather has measurable but limited associations with sales of the three leading products. The revised analysis is reproducible: it saves the data audit, cleaning counts, outlier flags, Task 3 output, coefficients, model comparison and charts. The main limitation is that the models explain little of sales variation. Future work should add promotion, price, stock availability, store characteristics and seasonality before using the output for stronger forecasts.")

doc.save(REPORT)
print(REPORT)

