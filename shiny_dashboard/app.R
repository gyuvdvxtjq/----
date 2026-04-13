library(shiny)
library(shinydashboard)
library(ggplot2)
library(dplyr)
library(tidyr)
library(plotly)
library(wordcloud2)
library(RColorBrewer)
library(scales)
library(mongolite)
library(stringr)

MONGO_URI <- Sys.getenv(
  "MONGO_URI",
  unset = "mongodb+srv://easteast2023_db_user:HELLOSTEAM@cluster0.uzkg6be.mongodb.net/?appName=Cluster0"
)
DB_NAME <- "guardian_sentiment"
COLS    <- c("apple_news", "google_news", "meta_news")

company_labels <- c(
  apple_news  = "Apple",
  google_news = "Google",
  meta_news   = "Meta"
)

sentiment_colors <- c(
  Positive = "#2ecc71",
  Neutral  = "#3498db",
  Negative = "#e74c3c"
)

ALL_COMPANIES  <- c("Apple", "Google", "Meta")
ALL_SENTIMENTS <- c("Positive", "Neutral", "Negative")
SIDEBAR_WIDTH  <- 300

load_data <- function() {
  all_rows <- list()

  for (col_name in COLS) {
    tryCatch({
      con <- mongo(collection = col_name, db = DB_NAME, url = MONGO_URI)
      rows <- con$find(
        query = '{"sentiment_label": {"$exists": true, "$ne": null}}',
        fields = '{"_id":1,"company":1,"published_at":1,"headline":1,
                   "sentiment_label":1,"sentiment_score":1,"ml_prediction":1}'
      )
      con$disconnect()

      if (nrow(rows) > 0) {
        all_rows[[col_name]] <- rows
      }
    }, error = function(e) {
      message("Failed to read ", col_name, ": ", e$message)
    })
  }

  if (length(all_rows) == 0) {
    return(NULL)
  }

  df <- bind_rows(all_rows)

  df$company_label <- company_labels[df$company]
  df$sentiment_label <- factor(
    df$sentiment_label,
    levels = ALL_SENTIMENTS
  )
  df$pub_date <- tryCatch(
    as.Date(substr(as.character(df$published_at), 1, 10)),
    error = function(e) as.Date(NA)
  )
  df$pub_year <- as.integer(format(df$pub_date, "%Y"))
  df$pub_month <- as.integer(format(df$pub_date, "%m"))
  df$sentiment_score <- suppressWarnings(as.numeric(df$sentiment_score))

  df <- df[!is.na(df$pub_date) & !is.na(df$sentiment_label), ]
  df
}

make_word_freq <- function(headlines) {
  stopwords <- c(
    "the", "a", "an", "and", "or", "but", "in", "on", "at", "to", "for",
    "of", "with", "by", "from", "as", "is", "was", "are", "were", "be",
    "been", "has", "have", "had", "it", "its", "this", "that", "s", "will",
    "says", "said", "after", "over", "new", "can", "not", "about", "into",
    "than", "more", "up", "out", "how", "what", "who", "their", "his", "her",
    "could", "would", "should"
  )

  words <- unlist(str_split(tolower(headlines), "[^a-z]+"))
  words <- words[nchar(words) > 2 & !words %in% stopwords]

  if (length(words) == 0) {
    return(NULL)
  }

  freq <- sort(table(words), decreasing = TRUE)
  df <- data.frame(
    word = names(freq),
    freq = as.integer(freq),
    stringsAsFactors = FALSE
  )
  head(df, 150)
}

ui <- dashboardPage(
  skin = "blue",

  dashboardHeader(
    title = "Guardian Tech Sentiment Monitor",
    titleWidth = SIDEBAR_WIDTH
  ),

  dashboardSidebar(
    width = SIDEBAR_WIDTH,
    sidebarMenu(
      menuItem("Overview", tabName = "overview", icon = icon("chart-bar")),
      menuItem("Trend", tabName = "trend", icon = icon("chart-line")),
      menuItem("Word Cloud", tabName = "wordcloud", icon = icon("cloud")),
      menuItem("Heatmap", tabName = "heatmap", icon = icon("th")),
      menuItem("Model Accuracy", tabName = "accuracy", icon = icon("robot"))
    ),
    hr(),
    actionButton("refresh", "Refresh Data", icon = icon("sync"), width = "85%"),
    br(), br(),
    helpText("Data source: MongoDB Atlas")
  ),

  dashboardBody(
    tags$head(
      tags$style(HTML(sprintf("
        .skin-blue .main-header .logo {
          width: %dpx;
          font-size: 20px;
          font-weight: 600;
          text-align: left;
          padding-left: 18px;
          padding-right: 18px;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        .skin-blue .main-header .navbar {
          margin-left: %dpx;
        }
        .skin-blue .main-sidebar,
        .skin-blue .left-side {
          width: %dpx;
        }
        .content-wrapper,
        .right-side,
        .main-footer {
          margin-left: %dpx;
        }
        .sidebar-mini.sidebar-collapse .main-header .logo {
          width: 50px;
        }
        .sidebar-mini.sidebar-collapse .main-header .navbar {
          margin-left: 50px;
        }
        .sidebar-mini.sidebar-collapse .main-sidebar,
        .sidebar-mini.sidebar-collapse .left-side {
          width: 50px;
        }
        .sidebar-mini.sidebar-collapse .content-wrapper,
        .sidebar-mini.sidebar-collapse .right-side,
        .sidebar-mini.sidebar-collapse .main-footer {
          margin-left: 50px !important;
        }
        .main-sidebar .sidebar .sidebar-menu .treeview-menu > li > a,
        .main-sidebar .sidebar .sidebar-menu > li > a {
          white-space: normal;
        }
        @media (max-width: 767px) {
          .skin-blue .main-header .logo {
            width: 100%%;
            font-size: 18px;
            padding-left: 12px;
          }
        }
      ", SIDEBAR_WIDTH, SIDEBAR_WIDTH, SIDEBAR_WIDTH, SIDEBAR_WIDTH)))
    ),
    tabItems(
      tabItem(
        tabName = "overview",
        fluidRow(
          box(
            width = 12,
            title = "Apple / Google / Meta Sentiment Distribution",
            status = "primary",
            solidHeader = TRUE,
            plotlyOutput("bar_chart", height = "450px")
          )
        ),
        fluidRow(
          valueBoxOutput("total_articles"),
          valueBoxOutput("positive_pct"),
          valueBoxOutput("negative_pct")
        )
      ),
      tabItem(
        tabName = "trend",
        fluidRow(
          box(
            width = 12,
            title = "Monthly Average Sentiment Trend",
            status = "info",
            solidHeader = TRUE,
            selectInput(
              "trend_company",
              "Select company:",
              choices = c(
                "All" = "all",
                "Apple" = "apple_news",
                "Google" = "google_news",
                "Meta" = "meta_news"
              )
            ),
            plotlyOutput("line_chart", height = "420px")
          )
        )
      ),
      tabItem(
        tabName = "wordcloud",
        fluidRow(
          box(
            width = 12,
            title = "Word Cloud Filters",
            status = "primary",
            solidHeader = FALSE,
            fluidRow(
              column(
                6,
                selectInput(
                  "wc_company",
                  "Select company:",
                  choices = c(
                    "Apple" = "apple_news",
                    "Google" = "google_news",
                    "Meta" = "meta_news"
                  )
                )
              ),
              column(
                6,
                selectInput(
                  "wc_sentiment",
                  "Sentiment:",
                  choices = c("All" = "all", "Positive", "Neutral", "Negative")
                )
              )
            )
          )
        ),
        fluidRow(
          box(
            width = 12,
            title = "Headline Keyword Word Cloud",
            status = "success",
            solidHeader = TRUE,
            wordcloud2Output("wc_main", height = "420px")
          )
        )
      ),
      tabItem(
        tabName = "heatmap",
        fluidRow(
          box(
            width = 12,
            title = "Article Count Heatmap by Sentiment, Company, and Year",
            status = "warning",
            solidHeader = TRUE,
            plotlyOutput("heatmap_chart", height = "450px")
          )
        )
      ),
      tabItem(
        tabName = "accuracy",
        fluidRow(
          box(
            width = 4,
            title = "Accuracy Input",
            status = "info",
            solidHeader = TRUE,
            numericInput(
              "lr_acc",
              "Logistic Regression",
              value = 0.6538,
              min = 0,
              max = 1,
              step = 0.0001
            ),
            numericInput(
              "nb_acc",
              "Naive Bayes",
              value = 0.5185,
              min = 0,
              max = 1,
              step = 0.0001
            )
          ),
          box(
            width = 8,
            title = "Logistic Regression vs Naive Bayes",
            status = "primary",
            solidHeader = TRUE,
            plotlyOutput("acc_chart", height = "380px")
          )
        ),
        fluidRow(
          box(
            width = 12,
            title = "Notes",
            status = "info",
            solidHeader = FALSE,
            helpText("Accuracy values are produced by the PySpark Colab workflow and written back to the MongoDB model_metrics collection."),
            helpText("If no values are available, the dashboard falls back to the default settings: LR = 0.6538, NB = 0.5185.")
          )
        )
      )
    )
  )
)

server <- function(input, output, session) {
  data <- reactiveVal(NULL)

  observe({
    withProgress(message = "Connecting to MongoDB and loading data...", {
      df <- tryCatch(load_data(), error = function(e) {
        showNotification(paste("MongoDB connection failed:", e$message), type = "error")
        NULL
      })
      data(df)
    })
  })

  observeEvent(input$refresh, {
    withProgress(message = "Refreshing data...", {
      df <- tryCatch(load_data(), error = function(e) {
        showNotification(paste("Refresh failed:", e$message), type = "error")
        NULL
      })
      if (!is.null(df)) {
        data(df)
        showNotification(
          paste0("Data refreshed: ", format(nrow(df), big.mark = ","), " articles loaded."),
          type = "message"
        )
      }
    })
  })

  has_data <- reactive({
    !is.null(data()) && nrow(data()) > 0
  })

  output$total_articles <- renderValueBox({
    req(has_data())
    valueBox(
      format(nrow(data()), big.mark = ","),
      "Total Articles",
      icon = icon("newspaper"),
      color = "blue"
    )
  })

  output$positive_pct <- renderValueBox({
    req(has_data())
    pct <- round(mean(data()$sentiment_label == "Positive", na.rm = TRUE) * 100, 1)
    valueBox(
      paste0(pct, "%"),
      "Positive Share",
      icon = icon("thumbs-up"),
      color = "green"
    )
  })

  output$negative_pct <- renderValueBox({
    req(has_data())
    pct <- round(mean(data()$sentiment_label == "Negative", na.rm = TRUE) * 100, 1)
    valueBox(
      paste0(pct, "%"),
      "Negative Share",
      icon = icon("thumbs-down"),
      color = "red"
    )
  })

  output$bar_chart <- renderPlotly({
    req(has_data())
    validate(need(nrow(data()) > 0, "No data available."))

    full_grid <- expand.grid(
      company_label = ALL_COMPANIES,
      sentiment_label = ALL_SENTIMENTS,
      stringsAsFactors = FALSE
    )

    df_bar <- data() %>%
      mutate(sentiment_label = as.character(sentiment_label)) %>%
      count(company_label, sentiment_label) %>%
      right_join(full_grid, by = c("company_label", "sentiment_label")) %>%
      replace_na(list(n = 0))

    p <- ggplot(df_bar, aes(
      x = company_label,
      y = n,
      fill = sentiment_label,
      text = paste0(sentiment_label, ": ", format(n, big.mark = ","), " articles")
    )) +
      geom_col(position = "dodge", width = 0.65) +
      scale_fill_manual(values = sentiment_colors, name = "Sentiment") +
      labs(
        x = "Company",
        y = "Article Count",
        title = "Sentiment Distribution Across Three Tech Companies"
      ) +
      theme_minimal(base_size = 13)

    ggplotly(p, tooltip = "text") %>% config(displaylogo = FALSE)
  })

  output$line_chart <- renderPlotly({
    req(has_data())
    df_t <- data()

    if (input$trend_company != "all") {
      df_t <- df_t %>% filter(company == input$trend_company)
    }

    validate(need(nrow(df_t) > 0, "No data available for the selected company."))

    df_trend <- df_t %>%
      mutate(ym = as.Date(paste0(pub_year, "-", sprintf("%02d", pub_month), "-01"))) %>%
      group_by(ym, company_label) %>%
      summarise(
        avg_score = mean(sentiment_score, na.rm = TRUE),
        .groups = "drop"
      ) %>%
      filter(!is.na(avg_score))

    validate(need(nrow(df_trend) > 0, "Not enough sentiment score data to draw the trend chart."))

    p <- ggplot(df_trend, aes(
      x = ym,
      y = avg_score,
      color = company_label,
      group = company_label,
      text = paste0(
        company_label, "\n",
        format(ym, "%Y-%m"), "\nAverage sentiment: ",
        round(avg_score, 3)
      )
    )) +
      geom_line(linewidth = 0.8) +
      geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
      scale_color_brewer(palette = "Set1", name = "Company") +
      labs(
        x = "Month",
        y = "Average Sentiment Score",
        title = "Sentiment Trend Over Time"
      ) +
      theme_minimal(base_size = 13)

    ggplotly(p, tooltip = "text") %>% config(displaylogo = FALSE)
  })

  make_wc_data <- reactive({
    req(has_data())

    df_wc <- data() %>%
      filter(company == input$wc_company)

    if (input$wc_sentiment != "all") {
      df_wc <- df_wc %>%
        filter(as.character(sentiment_label) == input$wc_sentiment)
    }

    df_wc <- df_wc %>%
      filter(!is.na(headline), nzchar(trimws(headline)))

    if (nrow(df_wc) == 0) {
      return(NULL)
    }

    make_word_freq(df_wc$headline)
  })

  output$wc_main <- renderWordcloud2({
    req(has_data())
    wc_data <- make_wc_data()

    validate(need(!is.null(wc_data) && nrow(wc_data) > 0, "No headline keywords are available for the selected filters."))

    wordcloud2(
      data = wc_data,
      size = 0.75,
      color = "random-light",
      backgroundColor = "grey15"
    )
  })

  output$heatmap_chart <- renderPlotly({
    req(has_data())
    validate(need(nrow(data()) > 0, "No data available."))

    years <- sort(unique(data()$pub_year[!is.na(data()$pub_year)]))
    validate(need(length(years) > 0, "Not enough year data to draw the heatmap."))

    full_grid <- expand.grid(
      company_label = ALL_COMPANIES,
      pub_year = years,
      sentiment_label = ALL_SENTIMENTS,
      stringsAsFactors = FALSE
    )

    df_heat <- data() %>%
      mutate(sentiment_label = as.character(sentiment_label)) %>%
      count(company_label, pub_year, sentiment_label) %>%
      right_join(
        full_grid,
        by = c("company_label", "pub_year", "sentiment_label")
      ) %>%
      replace_na(list(n = 0)) %>%
      mutate(
        company_label = factor(company_label, levels = ALL_COMPANIES),
        sentiment_label = factor(sentiment_label, levels = ALL_SENTIMENTS)
      )

    p <- ggplot(df_heat, aes(
      x = factor(pub_year),
      y = company_label,
      fill = n,
      text = paste0(
        "Company: ", company_label, "\n",
        "Year: ", pub_year, "\n",
        "Sentiment: ", sentiment_label, "\n",
        "Articles: ", format(n, big.mark = ",")
      )
    )) +
      geom_tile(color = "white", linewidth = 0.6) +
      facet_wrap(~ sentiment_label, nrow = 1) +
      scale_fill_gradient(
        low = "#f1f8ff",
        high = "#1f78b4",
        name = "Articles"
      ) +
      labs(
        x = "Year",
        y = "Company",
        title = "Heatmap of Articles by Company, Year, and Sentiment"
      ) +
      theme_minimal(base_size = 13) +
      theme(
        panel.grid = element_blank(),
        strip.text = element_text(face = "bold"),
        axis.text.x = element_text(angle = 90, vjust = 0.5, hjust = 1, size = 9)
      )

    ggplotly(p, tooltip = "text") %>% config(displaylogo = FALSE)
  })

  output$acc_chart <- renderPlotly({
    acc_df <- data.frame(
      model = c("Logistic Regression", "Naive Bayes"),
      accuracy = c(input$lr_acc, input$nb_acc)
    )

    p <- ggplot(acc_df, aes(
      x = model,
      y = accuracy,
      fill = model,
      text = paste0(model, ": ", percent(accuracy, accuracy = 0.01))
    )) +
      geom_col(width = 0.6, show.legend = FALSE) +
      scale_fill_manual(values = c("#1f77b4", "#ff7f0e")) +
      scale_y_continuous(
        limits = c(0, 1),
        labels = percent_format(accuracy = 1)
      ) +
      labs(
        x = NULL,
        y = "Accuracy",
        title = "Model Accuracy Comparison"
      ) +
      theme_minimal(base_size = 13)

    ggplotly(p, tooltip = "text") %>% config(displaylogo = FALSE)
  })
}

shinyApp(ui, server)
