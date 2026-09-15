library(DBI)
library(RSQLite)
connection <- DBI::dbConnect(
  RSQLite::SQLite(),
  dbname= "project1_raw_data.db"
)
DBI::dbListTables(connection)
top_products <- DBI::dbGetQuery(connection, "
SELECT
    item_nbr,
    SUM(units) AS total_units
FROM train
GROUP BY item_nbr
ORDER BY total_units DESC
LIMIT 3
")
sales_with_station <- dbGetQuery(connection, "
SELECT
t.date,
t.store_nbr,
t.item_nbr,
t.units,
k.station_nbr
FROM train AS t
INNER JOIN \"key\" AS k
ON t.store_nbr= k.store_nbr
WHERE t.item_nbr IN (45,9,5)
")
head(sales_with_station)
sales_weather <- dbGetQuery(connection, "
  SELECT
    t.date,
    t.store_nbr,
    t.item_nbr,
    t.units,
    k.station_nbr,
    w.tmax,
    w.tmin,
    w.tavg,
    w.dewpoint,
    w.heat,
    w.cool,
    w.preciptotal,
    w.snowfall,
    w.avgspeed,
    w.codesum
  FROM train AS t
  INNER JOIN \"key\" AS k
    ON t.store_nbr = k.store_nbr
  INNER JOIN weather AS w
    ON k.station_nbr = w.station_nbr
    AND t.date = w.date
  WHERE t.item_nbr IN (45, 9, 5)
")

dim(sales_weather)
head(sales_weather)
product_45_daily_sales <- dbGetQuery(connection, "
  SELECT
    t.date,
    SUM(t.units) AS daily_units,
    AVG(w.tavg) AS avg_temp
  FROM train AS t
  INNER JOIN \"key\" AS k
    ON t.store_nbr = k.store_nbr
  INNER JOIN weather AS w
    ON k.station_nbr = w.station_nbr
    AND t.date = w.date
  WHERE t.item_nbr = 45
  GROUP BY t.date
  ORDER BY t.date
")

head(product_45_daily_sales)

sales_weather$date <- as.Date(
  sales_weather$date
)

str(sales_weather$date)

missing_values <- colSums(
  is.na(sales_weather)
)

missing_values

fill_na_mean <- function(x) {
  x[is.na(x)] <- mean(x, na.rm = TRUE)
  x
}

sales_weather$tmax <- fill_na_mean(sales_weather$tmax)
sales_weather$tmin <- fill_na_mean(sales_weather$tmin)
sales_weather$tavg <- fill_na_mean(sales_weather$tavg)
sales_weather$dewpoint <- fill_na_mean(sales_weather$dewpoint)
sales_weather$heat <- fill_na_mean(sales_weather$heat)
sales_weather$cool <- fill_na_mean(sales_weather$cool)
sales_weather$preciptotal <- fill_na_mean(sales_weather$preciptotal)
sales_weather$avgspeed <- fill_na_mean(sales_weather$avgspeed)

sales_weather$snowfall <- NULL

colSums(
  is.na(sales_weather)
)

outlier_cutoffs <- tapply(
  sales_weather$units,
  sales_weather$item_nbr,
  function(x) quantile(x, 0.99)
)

sales_weather$outlier_flag <- sales_weather$units >
  outlier_cutoffs[
    as.character(sales_weather$item_nbr)
  ]

table(sales_weather$outlier_flag)

sales_weather$is_weekend <- weekdays(
  sales_weather$date
) %in% c(
  "Saturday",
  "Sunday"
)

sales_weather$is_rainy_day <- sales_weather$preciptotal > 0

head(
  sales_weather[, c(
    "date",
    "preciptotal",
    "is_weekend",
    "is_rainy_day"
  )]
)

all_dates <- sort(
  unique(sales_weather$date)
)

train_cutoff <- all_dates[
  floor(length(all_dates) * 0.70)
]

validation_cutoff <- all_dates[
  floor(length(all_dates) * 0.85)
]

train_data <- sales_weather[
  sales_weather$date <= train_cutoff,
]

validation_data <- sales_weather[
  sales_weather$date > train_cutoff &
    sales_weather$date <= validation_cutoff,
]

test_data <- sales_weather[
  sales_weather$date > validation_cutoff,
]

nrow(train_data)
nrow(validation_data)
nrow(test_data)

model_lr <- lm(
  units ~ factor(item_nbr) + tavg +
    preciptotal + avgspeed +
    is_weekend + is_rainy_day,
  data = train_data
)

summary(model_lr)

library(rpart)

model_tree <- rpart(
  units ~ factor(item_nbr) + tavg +
    preciptotal + avgspeed +
    is_weekend + is_rainy_day,
  data = train_data
)

summary(model_tree)


prediction_lr <- predict(
  model_lr,
  newdata = validation_data
)

prediction_tree <- predict(
  model_tree,
  newdata = validation_data
)

model_comparison <- data.frame(
  Model = c(
    "Linear Regression",
    "Decision Tree"
  ),
  
  RMSE = c(
    sqrt(mean(
      (validation_data$units - prediction_lr)^2
    )),
    sqrt(mean(
      (validation_data$units - prediction_tree)^2
    ))
  ),
  
  MAE = c(
    mean(abs(
      validation_data$units - prediction_lr
    )),
    mean(abs(
      validation_data$units - prediction_tree
    ))
  ),
  
  R_squared = c(
    1 - sum(
      (validation_data$units - prediction_lr)^2
    ) / sum(
      (validation_data$units -
         mean(validation_data$units))^2
    ),
    
    1 - sum(
      (validation_data$units - prediction_tree)^2
    ) / sum(
      (validation_data$units -
         mean(validation_data$units))^2
    )
  )
)

model_comparison
coef(summary(model_lr))

library(ggplot2)
install.packages("ggplot2")

library(ggplot2)

library(ggplot2)

ggplot(
  sales_weather,
  aes(
    x = tavg,
    y = units
  )
) +
  geom_point(
    alpha = 0.10,
    color = "steelblue"
  ) +
  geom_smooth(
    method = "lm",
    se = FALSE,
    color = "red"
  ) +
  facet_wrap(~ item_nbr) +
  coord_cartesian(
    ylim = c(0, 100)
  ) +
  labs(
    title = "Average Temperature and Sales by Product",
    x = "Average Temperature (F)",
    y = "Units Sold"
  )
ggsave(
  "temperature_vs_sales_by_product.png",
  width = 9,
  height = 5,
  dpi = 300
)

weekend_summary <- aggregate(
  units ~ item_nbr + is_weekend,
  data = sales_weather,
  FUN = mean
)

ggplot(
  weekend_summary,
  aes(
    x = is_weekend,
    y = units,
    fill = is_weekend
  )
) +
  geom_col() +
  facet_wrap(~ item_nbr) +
  labs(
    title = "Average Sales on Weekdays and Weekends",
    x = "Is Weekend?",
    y = "Average Units Sold"
  ) +
  theme(
    legend.position = "none"
  )

ggsave(
  "weekend_sales_by_product.png",
  width = 9,
  height = 5,
  dpi = 300
)


rainy_summary <- aggregate(
  units ~ item_nbr + is_rainy_day,
  data = sales_weather,
  FUN = mean
)

ggplot(
  rainy_summary,
  aes(
    x = is_rainy_day,
    y = units,
    fill = is_rainy_day
  )
) +
  geom_col() +
  facet_wrap(~ item_nbr) +
  labs(
    title = "Average Sales on Rainy and Non-Rainy Days",
    x = "Is Rainy Day?",
    y = "Average Units Sold"
  ) +
  theme(
    legend.position = "none"
  )

ggplot(
  sales_weather,
  aes(
    x = is_weekend,
    y = units
  )
) +
  geom_boxplot(
    fill = "steelblue",
    outlier.alpha = 0.2
  ) +
  coord_cartesian(
    ylim = c(0, 100)
  ) +
  labs(
    title = "Sales Spread on Weekdays and Weekends",
    x = "Is Weekend?",
    y = "Units Sold"
  )

ggsave(
  "rainy_sales_by_product.png",
  width = 9,
  height = 5,
  dpi = 300
)

ggsave(
  "weekday_weekend_boxplot.png",
  width = 9,
  height = 5,
  dpi = 300
)

weekend_summary

rainy_summary

rainy_plot <- ggplot(
  rainy_summary,
  aes(
    x = is_rainy_day,
    y = units,
    fill = is_rainy_day
  )
) +
  geom_col() +
  facet_wrap(~ item_nbr) +
  labs(
    title = "Average Sales on Rainy and Non-Rainy Days",
    x = "Is Rainy Day?",
    y = "Average Units Sold"
  ) +
  theme(legend.position = "none")

rainy_plot

ggsave(
  "rainy_sales_by_product.png",
  plot = rainy_plot,
  width = 9,
  height = 5,
  dpi = 300
)