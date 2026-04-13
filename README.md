# Guardian 新闻情感分析 Pipeline
## STAT S263F/2630SEF 大数据小组项目

## 项目简介

本项目构建了一套端到端的大数据情感分析 Pipeline，以 Apple、Google、Meta 三家科技公司为研究对象，
通过 The Guardian API 采集 2016 年至今的新闻报道，利用 PySpark Spark MLlib 进行情感分类，
并通过 R Shiny Dashboard 实时可视化呈现分析结果。

## 数据规模与模型结果

| 指标 | 数值 |
|------|------|
| 总文章数 | 39,519 篇 |
| Apple 新闻 | 17,214 篇 |
| Google 新闻 | 17,077 篇 |
| Meta 新闻 | 5,228 篇 |
| 时间跨度 | 2016 - 2026 |
| Logistic Regression 准确率 | **65.38%** |
| Naive Bayes 准确率 | 51.85% |
| 最优模型 | Logistic Regression |

> 注：使用 TextBlob 生成伪标签进行监督训练，考虑到新闻文本情感模糊性与标签噪声，65.38% 的准确率具有合理性。

## 技术栈

| 层 | 技术 |
|----|------|
| 数据采集 | Python + The Guardian API |
| 存储 | MongoDB Atlas（guardian_sentiment 库） |
| 情感标注 | TextBlob（伪标签生成） |
| 机器学习 | Google Colab + PySpark Spark MLlib（TF-IDF + LR / NaiveBayes）|
| 可视化 | R Shiny + shinydashboard + mongolite，部署于 shinyapps.io |

## 文件说明

| 文件 | 说明 |
|------|------|
| `crawler/guardian_crawler.py` | The Guardian API 爬虫（全量 + 补充分段，二合一） |
| `guardian_pyspark.ipynb` | Google Colab PySpark 情感分析 Notebook |
| `shiny_dashboard/app.R` | R Shiny Dashboard（直连 MongoDB，实时展示） |
| `shiny_dashboard/deploy.R` | 一键部署到 shinyapps.io 脚本 |

## 完整流程

```
1. crawler/guardian_crawler.py  →  采集新闻，存入 MongoDB Atlas
2. guardian_pyspark.ipynb       →  Colab：TextBlob 标注 + TF-IDF + LR/NB 训练，结果写回 MongoDB
3. shiny_dashboard/app.R        →  直连 MongoDB，实时可视化（5 个分析 Tab）
4. shiny_dashboard/deploy.R     →  部署到 shinyapps.io
```

## MongoDB 结构

- **DB**: `guardian_sentiment`
- **Collections**: `apple_news` / `google_news` / `meta_news`
- **原始字段**: `headline`, `trail_text`, `body_text`, `published_at`, `company`, `web_url`
- **PySpark 写回字段**: `sentiment_label`, `sentiment_score`, `ml_prediction`

## Dashboard 功能

| Tab | 内容 |
|-----|------|
| 数据概览 | 三家公司情感分布柱状图 + 总文章数/正负面占比 ValueBox |
| 时序趋势 | 情感分值月均折线图（可按公司筛选） |
| 词云分析 | 新闻标题高频词词云（可按公司 + 情感类别筛选） |
| 热力图 | 情感 × 公司 × 年份文章数热力图 |
| 模型准确率 | LR vs Naive Bayes 准确率对比柱状图 |

**在线访问**: https://liyea.shinyapps.io/guardian-sentiment/

## 运行步骤

### Step 1: 爬取数据

```bash
cd crawler
pip install requests pymongo python-dotenv

python guardian_crawler.py         # 全量采集（2016-至今）
python guardian_crawler.py --all   # 全量 + 2016-2019 补充分段（首次推荐）
```

> 需要在 `crawler/.env` 中配置 `GUARDIAN_API_KEY` 和 `MONGO_URI`。

### Step 2: Colab 情感分析

1. 上传 `guardian_pyspark.ipynb` 到 Google Colab
2. 依次运行所有 Cell（约 10-20 分钟）
3. Cell 7 把情感结果写回 MongoDB，Cell 8 验证写入数量

### Step 3: R Shiny 本地测试

```r
install.packages(c("shiny", "shinydashboard", "ggplot2", "dplyr", "tidyr",
                   "plotly", "wordcloud2", "RColorBrewer", "scales",
                   "mongolite", "stringr"))
# 在 RStudio 打开 shiny_dashboard/app.R，点 Run App
```

### Step 4: 部署到 shinyapps.io

```r
# 在 RStudio 中运行：
source("shiny_dashboard/deploy.R")
```

部署成功后访问：`https://liyea.shinyapps.io/guardian-sentiment/`

