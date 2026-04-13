# shinyapps.io 部署脚本
# 在 RStudio 中打开此文件，全选后运行

library(rsconnect)

# 账号配置
rsconnect::setAccountInfo(
  name   = 'liyea',
  token  = '8644B790A8D3030268A92235145FFE94',
  secret = 'sKfKmiToVzU9aGIIrMC4/XApIi9FtBOH2pjJR/bu'
)

# 部署 App
rsconnect::deployApp(
  appDir  = getwd(),   # 在 shiny_dashboard/ 目录下运行
  appName = "guardian-sentiment",
  account = "liyea",
  forceUpdate = TRUE
)
