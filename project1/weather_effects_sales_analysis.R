# Project 1: weather effects on product sales
# Run this script from the folder that contains project1_raw_data.db.

# Data Preparation
library(DBI)
library(RSQLite)
library(rpart)
library(ggplot2)

project_dir <- getwd()
db_path <- Sys.getenv("PROJECT1_DB_PATH",
  unset = file.path(project_dir, "project1_raw_data.db"))
output_dir <- Sys.getenv("PROJECT1_OUTPUT_DIR",
  unset = file.path(project_dir, "outputs"))
dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)

connection <- DBI::dbConnect(RSQLite::SQLite(), dbname = db_path)

# Task 1: find the three products with the largest total unit sales.
top_products <- DBI::dbGetQuery(connection, "
  SELECT item_nbr, SUM(units) AS total_units
  FROM train
  GROUP BY item_nbr
  ORDER BY total_units DESC
  LIMIT 3
")

# Task 2: join sales, store-to-station mapping and weather data.
# This list is made from Task 1, so the query does not hard-code product IDs.
top_product_id_sql <- paste(as.integer(top_products$item_nbr), collapse = ", ")
sales_weather_raw <- DBI::dbGetQuery(connection, sprintf("
  SELECT
    t.date, t.store_nbr, t.item_nbr, t.units, k.station_nbr,
    w.tavg, w.preciptotal, w.avgspeed, w.snowfall, w.codesum
  FROM train AS t
  INNER JOIN \"key\" AS k ON t.store_nbr = k.store_nbr
  INNER JOIN weather AS w
    ON k.station_nbr = w.station_nbr
    AND t.date = w.date
  WHERE t.item_nbr IN (%s)
", top_product_id_sql)
)
sales_weather_raw$date <- as.Date(sales_weather_raw$date)

# Task 3: daily sales and average temperature for the top-selling product.
focus_product_id <- top_products$item_nbr[1]
daily_sales_temperature <- DBI::dbGetQuery(
  connection,
  "
    SELECT t.date, SUM(t.units) AS daily_units,
      AVG(w.tavg) AS average_temperature_f
    FROM train AS t
    INNER JOIN \"key\" AS k ON t.store_nbr = k.store_nbr
    INNER JOIN weather AS w
      ON k.station_nbr = w.station_nbr AND t.date = w.date
    WHERE t.item_nbr = ?
    GROUP BY t.date
    ORDER BY t.date
  ",
  params = list(focus_product_id)
)

# Save an audit of special and missing values so it can be checked later.
weather_raw <- DBI::dbGetQuery(connection, "SELECT * FROM weather")
weather_value_audit <- data.frame(
  variable = names(weather_raw),
  special_or_blank_count = vapply(weather_raw, function(x) {
    sum(trimws(as.character(x)) %in% c("", "T", "M"), na.rm = TRUE)
  }, numeric(1)),
  missing_count = colSums(is.na(weather_raw)),
  row.names = NULL
)

codesum_text <- trimws(ifelse(is.na(sales_weather_raw$codesum),
  "", sales_weather_raw$codesum))
codesum_audit <- data.frame(
  status = c("Blank codesum retained", "Coded weather event"),
  rows = c(sum(codesum_text == ""), sum(codesum_text != ""))
)

# Data Cleaning and Feature Creation
# A blank codesum means no significant event was recorded. It is retained.
# RA and DZ identify a reported rain or drizzle event.
sales_weather_raw$is_reported_rain <- grepl("\\b(RA|DZ)\\b", codesum_text)

# Split by date before cleaning. This prevents future information leaking into training.
all_dates <- sort(unique(sales_weather_raw$date))
train_cutoff <- all_dates[floor(length(all_dates) * 0.70)]
validation_cutoff <- all_dates[floor(length(all_dates) * 0.85)]

train_raw <- sales_weather_raw[sales_weather_raw$date <= train_cutoff, ]
validation_raw <- sales_weather_raw[
  sales_weather_raw$date > train_cutoff &
    sales_weather_raw$date <= validation_cutoff, ]
test_raw <- sales_weather_raw[sales_weather_raw$date > validation_cutoff, ]

# Remove only rows missing a continuous predictor used by the models.
# No mean imputation is used, so artificial weather values are not created.
required_weather <- c("tavg", "preciptotal", "avgspeed")
clean_split <- function(data) data[complete.cases(data[, required_weather]), ]
train_clean <- clean_split(train_raw)
validation_clean <- clean_split(validation_raw)
test_clean <- clean_split(test_raw)

# Weekend controls for regular shopping patterns, separate from weather effects.
add_features <- function(data) {
  data$is_weekend <- weekdays(data$date) %in% c("Saturday", "Sunday")
  data$product <- factor(data$item_nbr, levels = top_products$item_nbr,
    labels = paste("Product", top_products$item_nbr))
  data
}
train_clean <- add_features(train_clean)
validation_clean <- add_features(validation_clean)
test_clean <- add_features(test_clean)

# Zero sales are valid observations and are retained. High sales are flagged,
# rather than removed, using the product-specific 99th percentile in training data.
outlier_cutoffs <- do.call(rbind, lapply(top_products$item_nbr, function(item) {
  item_sales <- train_clean$units[train_clean$item_nbr == item]
  data.frame(item_nbr = item,
    upper_99th_percentile = unname(quantile(item_sales, 0.99)))
}))
flag_high_sales <- function(data) {
  cutoffs <- outlier_cutoffs$upper_99th_percentile[
    match(data$item_nbr, outlier_cutoffs$item_nbr)]
  data$is_high_sales_outlier <- data$units > cutoffs
  data
}
train_clean <- flag_high_sales(train_clean)
validation_clean <- flag_high_sales(validation_clean)
test_clean <- flag_high_sales(test_clean)

outlier_summary <- do.call(rbind, lapply(top_products$item_nbr, function(item) {
  item_data <- train_clean[train_clean$item_nbr == item, ]
  data.frame(
    item_nbr = item,
    zero_sales_rows = sum(item_data$units == 0),
    zero_sales_percent = round(mean(item_data$units == 0) * 100, 2),
    high_sales_rows = sum(item_data$is_high_sales_outlier),
    upper_99th_percentile = outlier_cutoffs$upper_99th_percentile[
      outlier_cutoffs$item_nbr == item]
  )
}))

data_summary <- data.frame(
  split = c("Training", "Validation", "Test"),
  raw_rows = c(nrow(train_raw), nrow(validation_raw), nrow(test_raw)),
  clean_rows = c(nrow(train_clean), nrow(validation_clean), nrow(test_clean)),
  removed_for_missing_continuous_weather = c(
    nrow(train_raw) - nrow(train_clean),
    nrow(validation_raw) - nrow(validation_clean),
    nrow(test_raw) - nrow(test_clean))
)

# Predictive Models
# Separate models allow weather effects to differ by product.
model_formula <- units ~ tavg + preciptotal + avgspeed +
  is_reported_rain + is_weekend
fit_linear <- function(item) {
  lm(model_formula, data = train_clean[train_clean$item_nbr == item, ])
}

# A shallow, cross-validated tree remains readable. Tree outputs are treated as
# diagnostic only if their validation results are weaker than linear regression.
fit_tree <- function(item) {
  rpart(model_formula,
    data = train_clean[train_clean$item_nbr == item, ],
    method = "anova",
    control = rpart.control(cp = 0.001, minsplit = 500, maxdepth = 2, xval = 10))
}
prune_lowest_xerror <- function(tree) {
  best_cp <- tree$cptable[which.min(tree$cptable[, "xerror"]), "CP"]
  prune(tree, cp = best_cp)
}

product_ids <- top_products$item_nbr
models_lr <- lapply(product_ids, fit_linear)
names(models_lr) <- as.character(product_ids)
set.seed(123)
trees_unpruned <- lapply(product_ids, fit_tree)
names(trees_unpruned) <- as.character(product_ids)
trees <- lapply(trees_unpruned, prune_lowest_xerror)

# Model Outputs
coefficients <- do.call(rbind, lapply(names(models_lr), function(item) {
  result <- as.data.frame(coef(summary(models_lr[[item]])))
  result$variable <- rownames(result)
  rownames(result) <- NULL
  result$product <- paste("Product", item)
  result
}))
coefficients <- coefficients[, c("product", "variable", "Estimate",
  "Std. Error", "t value", "Pr(>|t|)")]
names(coefficients)[6] <- "p_value"
coefficients$statistically_reliable <- coefficients$p_value < 0.05

tree_importance <- do.call(rbind, lapply(names(trees), function(item) {
  importance <- trees[[item]]$variable.importance
  if (is.null(importance) || length(importance) == 0) {
    return(data.frame(product = paste("Product", item),
      feature = NA, importance = NA))
  }
  data.frame(product = paste("Product", item),
    feature = names(importance), importance = unname(importance))
}))

make_metrics <- function(product, model, dataset, actual, predicted) {
  data.frame(
    product = paste("Product", product), model = model, dataset = dataset,
    RMSE = sqrt(mean((actual - predicted)^2)),
    MAE = mean(abs(actual - predicted)),
    R_squared = 1 - sum((actual - predicted)^2) /
      sum((actual - mean(actual))^2)
  )
}
evaluate_set <- function(dataset, label) {
  do.call(rbind, lapply(product_ids, function(item) {
    item_data <- dataset[dataset$item_nbr == item, ]
    rbind(
      make_metrics(item, "Linear regression", label, item_data$units,
        predict(models_lr[[as.character(item)]], newdata = item_data)),
      make_metrics(item, "Pruned decision tree", label, item_data$units,
        predict(trees[[as.character(item)]], newdata = item_data))
    )
  }))
}
model_metrics <- rbind(
  evaluate_set(validation_clean, "Validation"),
  evaluate_set(test_clean, "Test")
)

selected_models <- do.call(rbind, lapply(product_ids, function(item) {
  candidates <- model_metrics[
    model_metrics$product == paste("Product", item) &
      model_metrics$dataset == "Validation", ]
  candidates[which.min(candidates$RMSE), ]
}))

# Visualisations
chart_data <- rbind(train_clean, validation_clean, test_clean)
chart_data$rain_status <- factor(chart_data$is_reported_rain,
  levels = c(FALSE, TRUE),
  labels = c("No reported rain code", "Rain or drizzle reported"))

temperature_plot <- ggplot(chart_data, aes(x = tavg, y = units)) +
  geom_point(alpha = 0.07, colour = "steelblue") +
  geom_smooth(method = "lm", se = TRUE, colour = "firebrick") +
  facet_wrap(~ product) + coord_cartesian(ylim = c(0, 200)) +
  labs(title = "Temperature and sales by product",
    subtitle = "Each point is one store product day",
    x = "Average temperature (degrees F)",
    y = "Units sold per store per day",
    caption = "The displayed y-axis is limited to 0 to 200 units for readability. Trend lines use all records.") +
  theme_minimal()

rain_summary <- aggregate(units ~ product + rain_status, chart_data, mean)
rain_plot <- ggplot(rain_summary, aes(x = rain_status, y = units,
  fill = rain_status)) +
  geom_col() + facet_wrap(~ product) +
  labs(title = "Average sales by recorded rain status",
    subtitle = "A rain event is an RA or DZ code in the weather record",
    x = "Recorded weather status",
    y = "Average units sold per store per day",
    fill = "Recorded weather status") +
  theme_minimal()

wind_plot <- ggplot(chart_data, aes(x = avgspeed, y = units)) +
  geom_point(alpha = 0.07, colour = "darkgreen") +
  geom_smooth(method = "lm", se = TRUE, colour = "firebrick") +
  facet_wrap(~ product) + coord_cartesian(ylim = c(0, 200)) +
  labs(title = "Wind speed and sales by product",
    subtitle = "Each point is one store product day",
    x = "Average wind speed (mph)",
    y = "Units sold per store per day",
    caption = "The displayed y-axis is limited to 0 to 200 units for readability. Trend lines use all records.") +
  theme_minimal()

save_tree <- function(tree, file_name, title) {
  png(file.path(output_dir, file_name), width = 2400, height = 1600, res = 200)
  par(mar = c(1, 1, 3, 1))
  if (nrow(tree$frame) == 1) {
    plot.new()
    title(main = title, line = 1)
    text(0.5, 0.52, paste0("Root node only\nPredicted sales: ",
      round(tree$frame$yval[1], 2),
      " units per store per day\nNo split improved cross-validated performance"),
      cex = 1.1)
  } else {
    plot(tree, uniform = TRUE, compress = TRUE)
    text(tree, use.n = TRUE, cex = 0.8)
    title(main = title, line = 1)
  }
  dev.off()
}
for (item in product_ids) {
  save_tree(trees[[as.character(item)]],
    paste0("decision_tree_product_", item, ".png"),
    paste("Product", item, "pruned decision tree"))
}

ggsave(file.path(output_dir, "temperature_sales_by_product.png"),
  temperature_plot, width = 10, height = 6, dpi = 300)
ggsave(file.path(output_dir, "recorded_rain_sales_by_product.png"),
  rain_plot, width = 10, height = 6, dpi = 300)
ggsave(file.path(output_dir, "wind_speed_sales_by_product.png"),
  wind_plot, width = 10, height = 6, dpi = 300)

write.csv(top_products, file.path(output_dir, "top_products.csv"), row.names = FALSE)
write.csv(daily_sales_temperature, file.path(output_dir, "daily_sales_temperature.csv"), row.names = FALSE)
write.csv(weather_value_audit, file.path(output_dir, "weather_value_audit.csv"), row.names = FALSE)
write.csv(codesum_audit, file.path(output_dir, "codesum_audit.csv"), row.names = FALSE)
write.csv(data_summary, file.path(output_dir, "data_summary.csv"), row.names = FALSE)
write.csv(outlier_summary, file.path(output_dir, "outlier_summary.csv"), row.names = FALSE)
write.csv(coefficients, file.path(output_dir, "linear_coefficients.csv"), row.names = FALSE)
write.csv(tree_importance, file.path(output_dir, "tree_importance.csv"), row.names = FALSE)
write.csv(model_metrics, file.path(output_dir, "model_metrics.csv"), row.names = FALSE)
write.csv(selected_models, file.path(output_dir, "selected_models.csv"), row.names = FALSE)

print(top_products)
print(head(daily_sales_temperature))
print(weather_value_audit)
print(codesum_audit)
print(data_summary)
print(outlier_summary)
print(coefficients)
print(tree_importance)
print(model_metrics)
print(selected_models)

DBI::dbDisconnect(connection)



