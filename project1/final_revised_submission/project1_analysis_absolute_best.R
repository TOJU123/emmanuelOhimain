# Recalculation for the enhanced final report.
# Inputs stay in the user's project folder; outputs are saved in this task workspace.

library(DBI)
library(RSQLite)
library(rpart)
library(ggplot2)

# Run the script from the RStudio Project folder that contains the database.
project_dir <- getwd()
output_dir <- getwd()
dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)

connection <- DBI::dbConnect(
  RSQLite::SQLite(),
  dbname = file.path(project_dir, "project1_raw_data.db")
)

top_products <- DBI::dbGetQuery(connection, "
SELECT item_nbr, SUM(units) AS total_units
FROM train
GROUP BY item_nbr
ORDER BY total_units DESC
LIMIT 3
")

sales_weather_raw <- DBI::dbGetQuery(connection, "
SELECT
  t.date, t.store_nbr, t.item_nbr, t.units, k.station_nbr,
  w.tavg, w.preciptotal, w.avgspeed, w.snowfall, w.codesum
FROM train AS t
INNER JOIN \"key\" AS k ON t.store_nbr = k.store_nbr
INNER JOIN weather AS w ON k.station_nbr = w.station_nbr AND t.date = w.date
WHERE t.item_nbr IN (45, 9, 5)
")
sales_weather_raw$date <- as.Date(sales_weather_raw$date)

weather_raw <- DBI::dbGetQuery(connection, "SELECT * FROM weather")
special_value_check <- sapply(weather_raw, function(x) {
  sum(trimws(as.character(x)) %in% c("", "T", "M"), na.rm = TRUE)
})
missing_value_check <- colSums(is.na(weather_raw))

# A reported rain event is rain (RA) or drizzle (DZ) in codesum.
# Thunderstorm-only codes are not automatically assumed to mean rain.
codesum_clean <- trimws(sales_weather_raw$codesum)
sales_weather_raw$is_rainy_day <- ifelse(
  is.na(codesum_clean) | codesum_clean == "",
  NA,
  grepl("RA|DZ", codesum_clean)
)

# Date split happens before cleaning to prevent information from future dates leaking into training.
all_dates <- sort(unique(sales_weather_raw$date))
train_cutoff <- all_dates[floor(length(all_dates) * 0.70)]
validation_cutoff <- all_dates[floor(length(all_dates) * 0.85)]
train_raw <- sales_weather_raw[sales_weather_raw$date <= train_cutoff, ]
validation_raw <- sales_weather_raw[sales_weather_raw$date > train_cutoff &
  sales_weather_raw$date <= validation_cutoff, ]
test_raw <- sales_weather_raw[sales_weather_raw$date > validation_cutoff, ]

required_weather <- c("tavg", "preciptotal", "avgspeed", "is_rainy_day")
train_clean <- train_raw[complete.cases(train_raw[, required_weather]), ]
validation_clean <- validation_raw[
  complete.cases(validation_raw[, required_weather]), ]
test_clean <- test_raw[complete.cases(test_raw[, required_weather]), ]

add_weekend <- function(data) {
  data$is_weekend <- weekdays(data$date) %in% c("Saturday", "Sunday")
  data
}
train_clean <- add_weekend(train_clean)
validation_clean <- add_weekend(validation_clean)
test_clean <- add_weekend(test_clean)

# Separate models allow weather effects to differ by product.
fit_linear <- function(item) {
  lm(units ~ tavg + preciptotal + avgspeed + is_weekend + is_rainy_day,
     data = train_clean[train_clean$item_nbr == item, ])
}
fit_tree <- function(item) {
  rpart(units ~ tavg + preciptotal + avgspeed + is_weekend + is_rainy_day,
        data = train_clean[train_clean$item_nbr == item, ],
        method = "anova",
        control = rpart.control(cp = 0.001, minsplit = 20))
}
prune_lowest_xerror <- function(tree) {
  best_cp <- tree$cptable[which.min(tree$cptable[, "xerror"]), "CP"]
  prune(tree, cp = best_cp)
}

models_lr <- lapply(c(5, 9, 45), fit_linear)
names(models_lr) <- c("5", "9", "45")
# Makes decision-tree cross-validation reproducible when the script is rerun.
set.seed(123)
trees_unpruned <- lapply(c(5, 9, 45), fit_tree)
names(trees_unpruned) <- c("5", "9", "45")
trees <- lapply(trees_unpruned, prune_lowest_xerror)

coefficients <- do.call(rbind, lapply(names(models_lr), function(item) {
  out <- as.data.frame(coef(summary(models_lr[[item]])))
  out$Variable <- rownames(out)
  rownames(out) <- NULL
  out$Product <- paste("Product", item)
  out
}))
coefficients <- coefficients[, c("Product", "Variable", "Estimate",
  "Std. Error", "t value", "Pr(>|t|)")]
names(coefficients)[6] <- "p_value"

tree_importance <- do.call(rbind, lapply(names(trees), function(item) {
  importance <- trees[[item]]$variable.importance
  if (is.null(importance) || length(importance) == 0) return(NULL)
  data.frame(Product = paste("Product", item), Feature = names(importance),
             Importance = unname(importance))
}))

make_metrics <- function(product, model, dataset, actual, predicted) {
  data.frame(
    Product = paste("Product", product), Model = model, Dataset = dataset,
    RMSE = sqrt(mean((actual - predicted)^2)),
    MAE = mean(abs(actual - predicted)),
    R_squared = 1 - sum((actual - predicted)^2) /
      sum((actual - mean(actual))^2)
  )
}
evaluate_set <- function(dataset, label) {
  do.call(rbind, lapply(c(5, 9, 45), function(item) {
    data <- dataset[dataset$item_nbr == item, ]
    rbind(
      make_metrics(item, "Linear Regression", label, data$units,
                   predict(models_lr[[as.character(item)]], newdata = data)),
      make_metrics(item, "Pruned Decision Tree", label, data$units,
                   predict(trees[[as.character(item)]], newdata = data))
    )
  }))
}
model_metrics <- rbind(
  evaluate_set(validation_clean, "Validation"),
  evaluate_set(test_clean, "Test")
)

data_summary <- data.frame(
  Split = c("Training", "Validation", "Test"),
  Raw_rows = c(nrow(train_raw), nrow(validation_raw), nrow(test_raw)),
  Clean_rows = c(nrow(train_clean), nrow(validation_clean), nrow(test_clean))
)

chart_data <- rbind(train_clean, validation_clean, test_clean)
chart_data$product <- factor(chart_data$item_nbr, levels = c(5, 9, 45),
  labels = c("Product 5", "Product 9", "Product 45"))
chart_data$rain_status <- factor(chart_data$is_rainy_day, levels = c(FALSE, TRUE),
  labels = c("Non-rainy day", "Rainy day"))

temperature_plot <- ggplot(chart_data, aes(x = tavg, y = units)) +
  geom_point(alpha = 0.08, color = "steelblue") +
  geom_smooth(method = "lm", se = TRUE, color = "firebrick") +
  facet_wrap(~ product) + coord_cartesian(ylim = c(0, 200)) +
  labs(title = "Average Temperature and Sales by Product",
       subtitle = "Each point is one store-product-day",
       x = "Average temperature (F)", y = "Units sold per store per day",
       caption = "The visible y-axis is limited to 0-200 units so typical sales are readable. The fitted trend uses all records.") +
  theme_minimal()

rain_summary <- aggregate(units ~ product + rain_status, chart_data, mean)
rain_plot <- ggplot(rain_summary, aes(x = rain_status, y = units, fill = rain_status)) +
  geom_col() + facet_wrap(~ product) +
  labs(title = "Average Sales on Rainy and Non-Rainy Days",
       subtitle = "Rain is defined from reported RA or DZ codes in codesum",
       x = "Weather condition", y = "Average units sold per store per day",
       fill = "Weather condition") + theme_minimal()

wind_plot <- ggplot(chart_data, aes(x = avgspeed, y = units)) +
  geom_point(alpha = 0.08, color = "darkgreen") +
  geom_smooth(method = "lm", se = TRUE, color = "firebrick") +
  facet_wrap(~ product) + coord_cartesian(ylim = c(0, 200)) +
  labs(title = "Wind Speed and Sales by Product",
       subtitle = "Each point is one store-product-day",
       x = "Average wind speed", y = "Units sold per store per day",
       caption = "The visible y-axis is limited to 0-200 units so typical sales are readable. The fitted trend uses all records.") +
  theme_minimal()

coefficient_chart <- subset(coefficients,
  Variable %in% c("tavg", "preciptotal", "is_rainy_dayTRUE"))
coefficient_chart$Variable <- factor(
  coefficient_chart$Variable,
  levels = c("tavg", "preciptotal", "is_rainy_dayTRUE"),
  labels = c("Temperature per 1 F", "Precipitation amount", "Rainy day")
)
effects_plot <- ggplot(coefficient_chart,
  aes(x = Variable, y = Estimate, fill = Estimate > 0)) +
  geom_col(show.legend = FALSE) + facet_wrap(~ Product, scales = "free_y") +
  coord_flip() +
  scale_fill_manual(values = c("TRUE" = "steelblue", "FALSE" = "firebrick")) +
  labs(title = "Estimated Weather Effects on Sales by Product",
       subtitle = "Coefficients from separate linear regressions",
       x = NULL, y = "Estimated change in units sold per store per day") +
  theme_minimal()

save_tree <- function(tree, file_name, title) {
  png(file.path(output_dir, file_name), width = 3000, height = 2200, res = 220)
  par(mar = c(1, 1, 4, 1))
  if (nrow(tree$frame) == 1) {
    plot.new()
    title(main = title, line = 2)
    text(0.5, 0.55,
      paste0("Root node\nPredicted sales: ", round(tree$frame$yval[1], 2),
        " units per store per day\nNo split improved cross-validated performance"),
      cex = 1.1
    )
  } else {
    plot(tree, uniform = TRUE, compress = TRUE)
    text(tree, use.n = TRUE, cex = 0.55)
    title(main = title, line = 2)
  }
  dev.off()
}

save_tree(trees[["5"]], "decision_tree_product_5.png",
  "Product 5 Pruned Decision Tree: No Useful Split")
save_tree(trees[["9"]], "decision_tree_product_9.png",
  "Product 9 Pruned Decision Tree")
save_tree(trees[["45"]], "decision_tree_product_45.png",
  "Product 45 Pruned Decision Tree")

ggsave(file.path(output_dir, "temperature_vs_sales_by_product.png"),
  temperature_plot, width = 10, height = 6, dpi = 300)
ggsave(file.path(output_dir, "rainy_sales_by_product.png"),
  rain_plot, width = 10, height = 6, dpi = 300)
ggsave(file.path(output_dir, "wind_speed_sales_by_product.png"),
  wind_plot, width = 10, height = 6, dpi = 300)
ggsave(file.path(output_dir, "weather_effects_by_product.png"),
  effects_plot, width = 10, height = 6, dpi = 300)

write.csv(top_products, file.path(output_dir, "top_products.csv"), row.names = FALSE)
write.csv(data_summary, file.path(output_dir, "data_summary.csv"), row.names = FALSE)
write.csv(coefficients, file.path(output_dir, "linear_coefficients.csv"), row.names = FALSE)
write.csv(tree_importance, file.path(output_dir, "tree_importance.csv"), row.names = FALSE)
write.csv(model_metrics, file.path(output_dir, "model_metrics.csv"), row.names = FALSE)

print(top_products)
print(data_summary)
print(coefficients)
print(tree_importance)
print(model_metrics)
DBI::dbDisconnect(connection)
