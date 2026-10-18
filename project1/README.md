# Weather effects on product sales

## Purpose

This project examines whether temperature, precipitation, wind speed and recorded rain are associated with sales of the three highest-selling products in the supplied retail database.

The unit of analysis is one store-product-day. For example, a value of 20 means an average of 20 units of one product sold by one store on one day. It is not total chain sales.

## Files

- `weather_effects_sales_analysis.R` - the complete R analysis.
- `Project 1 Weather Effects Final Report.docx` - the written report.
- `outputs/` - charts and reproducible CSV outputs created by the script.

## Run the project

1. Put `weather_effects_sales_analysis.R` in the same working folder as `project1_raw_data.db`.
2. Open that folder as an RStudio project.
3. Open the R script and use **Source** to run it from top to bottom.
4. The script creates an `outputs` folder containing the charts, audit tables, model results and Task 3 daily-sales table.

Packages used: DBI, RSQLite, rpart and ggplot2. Install any missing package once in the RStudio Console before running the script, for example `install.packages("ggplot2")`. Do not put installation commands inside the script.

## Main analytical decisions

- The top three products are found by SQL each time the script runs. Their IDs are not typed into the data query.
- Sales are joined to the correct weather station using the store key.
- Dates are split chronologically: 70% training, 15% validation and 15% test.
- Blank `codesum` records are retained. They mean that no significant weather event was coded; they are not treated as missing weather data.
- A reported-rain feature is TRUE only when the `codesum` field contains RA or DZ. This is a recorded-weather indicator, not proof that every other day was completely dry.
- Rows are removed only when a required continuous predictor (temperature, precipitation or wind speed) is missing. No mean imputation is used.
- Zero sales are retained because they are valid observations. Sales above the product-specific training 99th percentile are flagged, not deleted.
- Separate linear regressions are fitted for Products 45, 9 and 5 so weather effects can differ by product. Shallow, cross-validated decision trees are compared as a secondary model.
- Model selection uses validation RMSE. The held-back test set is used once for the final check.

## Outputs

The script saves:

- `top_products.csv`
- `daily_sales_temperature.csv`
- `weather_value_audit.csv`
- `codesum_audit.csv`
- `data_summary.csv`
- `outlier_summary.csv`
- `linear_coefficients.csv`
- `tree_importance.csv`
- `model_metrics.csv`
- `selected_models.csv`
- three weather charts and three shallow decision-tree plots.

