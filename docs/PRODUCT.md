# ALL TIME — 产品定义（Phase 1）

2026-12-24 她确认：按 9 个 Phase 重构为个人操作系统（Personal OS），逐阶段执行。

**定位**：统一的个人管理系统。时间、知识、身体、数字资源、日常生活在同一系统形成联系。不是服务器监控、学习统计、健康记录的拼凑。

**五大领域**：Infrastructure 基础设施（服务器/网络/API/云盘/设备）· AI Resources（模型/额度/Token/费用）· Learning 学习（语言/阅读/知识/进度）· Health 健康（活动/饮食/睡眠/体征，只记录趋势不做医学诊断）· Life Management 生活管理（计划/任务/习惯/目标/自动化）。

**一级导航（定版）**：总览 Dashboard / 计划 Planning / 学习 Learning / 健康 Health / 基础设施 Infrastructure（服务器+AI+云盘合并）/ 设置 Settings。AI 助手为全局能力，不占底部导航。

**原则**：一个统一入口；数据集中管理不重复维护；时间为主线，所有活动可关联时间；可视化展示趋势；AI 做分析总结不只聊天；模块化低耦合。轻量、流畅、苹果设计准则优先于华丽效果。只针对 iPhone 16 Pro Max。学习时间自动记录、本人不可改（防作弊）。

**视觉（Phase 2）**：现代极简+理性数据美学。浅色：背景 #F5F6F3、卡 #FFFFFF、字 #202522、次字 #858C86、主色 #648A78、成功 #4B9973、警告 #D7A34F、异常 #D36B68。深色单独成套。字阶 28/20/17/16/13，数字等宽，间距页边距16/组间16/组内8，触控≥44pt，SF Symbols 一套。Logo 为无限丝带（她 2026-12-24 给的新 logo），品牌系统定后再定稿细节。

**数据（Phase 3 起）**：统一数据层，核心实体 User/Event/Task/Habit/Goal/LearningSession/ReadingRecord/HealthRecord/Workout/Server/Service/APIUsage/AIModel/ResourceUsage/Notification；活动统一带开始/结束/时长/来源/模块/关联目标。展示层→业务层→数据源层，模块经统一接口（/api/v1/superapp/*）交换，不直连彼此内部实现。

**9 Phase**：1 产品定义 ✓ 2 视觉系统 3 基础框架 4 基础设施 5 学习系统 6 健康系统 7 生活管理 8 AI 智能化 9 发布与维护。逐阶段推进，每阶段 CI 绿+真机确认再进下一阶段；现有功能保留不丢。
