# Project 1: Weather effects on product sales

## What this project does

This project examines whether weather is associated with the sales of the three highest-selling products in the supplied store-sales database: Products 45, 9 and 5. Each row used for analysis represents one product sold in one store on one day. Therefore, sales results are reported as **units sold per store per day**, not total company sales.

## Files to submit

- `Project 1 Absolute Best Revised Report.docx` — the final business report.
- `project1_analysis_absolute_best.R` — the complete R script.
- `README.md` — this guide.
- `temperature_vs_sales_by_product.png`, `rainy_sales_by_product.png`, `wind_speed_sales_by_product.png`, and `weather_effects_by_product.png` — the four weather charts used in the report.
- `decision_tree_product_5.png`, `decision_tree_product_9.png` and `decision_tree_product_45.png` — the decision-tree diagrams. Product 5's root-only tree is included as evidence that no useful split was found.

The CSV files are supporting outputs made by the script. They make the figures and tables easier to check.

## How to run the script

1. Put `project1_analysis_absolute_best.R` in the same folder as `project1_raw_data.db`.
2. Open the folder as an RStudio Project.
3. Install packages once if needed:

```r
install.packages(c("DBI", "RSQLite", "rpart", "ggplot2"))
```

4. Open the script and click **Source**. Do not put `install.packages()` inside the submitted script.
5. The script creates or updates the charts and CSV output files in the same folder, then closes the database connection.

## Main method

The database tables were joined using store number, station number and date. The data was split by date before cleaning: the earliest 70% of dates form training data, the next 15% validation data, and the final 15% test data. This mirrors a real forecast: later information is never used to prepare earlier data.

The final analysis uses complete cases for average temperature, rainfall amount, wind speed and rain status. No missing weather value is replaced with a mean, so no artificial stack of identical temperature values is introduced. Rain is identified only where the weather-code text contains `RA` or `DZ`; blank or missing weather codes are treated as unknown and excluded rather than being guessed as dry or rainy.

Separate linear-regression and pruned decision-tree models are fitted for every product. They are compared on validation data using RMSE, MAE and R-squared. The test set is used once after that comparison to provide an honest final check.

## Important interpretation

Weather variables have statistically reliable associations for several products, but their prediction accuracy is limited. This means the results are useful for planning and discussion, not for automatic stock ordering by themselves. Product 45 has the clearest weather relationship: warmer temperatures and heavier precipitation are associated with lower sales. Product 5 has a small positive temperature relationship. Product 9 has a negative temperature relationship. Wind speed is positively associated with sales in all three product-specific linear models.

## Notes on excluded fields

`snowfall` has substantial missingness and is not used because the final scope focuses on the three comparable weather drivers: temperature, rainfall and wind. `codesum` is not used as a direct model predictor, but it is used to create the rainy-day feature. The audit in the R script checks for special values such as `T`, `M`, and empty strings before modelling.
