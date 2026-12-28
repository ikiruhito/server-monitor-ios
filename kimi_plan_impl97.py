import importlib.util, os, subprocess, time
from concurrent.futures import ThreadPoolExecutor, as_completed
spec = importlib.util.spec_from_file_location("s", os.path.expanduser("~/kimi_screenshot_refactor.py"))
s = importlib.util.module_from_spec(spec); spec.loader.exec_module(s)
PLAN = os.path.expanduser("~/kimi-ui-plan")
ROOT = os.path.expanduser("~/monitor-ios")
def section(name, limit=8000):
    return open(os.path.join(PLAN, name + ".md"), encoding="utf-8").read()[:limit]
def diff_for(rel, limit=14000):
    r = subprocess.run(["git", "diff", "HEAD~3..HEAD", "--", rel],
                       cwd=ROOT, capture_output=True, text=True)
    d = r.stdout
    return d[:limit] + ("\n[diff truncated]" if len(d) > limit else "")

IRON = """本轮是 round97：round96 已落地（4文件+10/-3，提交 3455f6e；CI489(4d0defd) completed success、CI490(c6b1d53) in_progress、CI491(3455f6e) pending，只看编译不催出包）：cloud 无配置 loadShares 提前返回前递增 sharesGeneration 防在途旧请求回写覆盖无配置错误；library 刷新失败仍展示旧文件时 fileCount 摘要按实际展示文件数兜底防计数矛盾；serverai healthState 与核心非 ok 同口径（核心 unknown/disabled 时标题降 degraded 不与副文矛盾）；settings refreshAll 期间用户新输入地址/令牌后不回写旧校验成功结果。round95 六项（services 弹窗禁用原因分开写/serverai 核心非 ok 不冒充全正常+已停数提示/cloud 无配置复位 sharesLoading/photo 双标记取最早行/library fileCount 不小于已加载数/root-plan2 picker44pt+submitKB guard）与 round94 三项（services 弹窗禁用原因/cloud sharesLoading 驱动+初始 true）已在 round96 逐条回归确认无误，其余路 round96 0改确认，health/services 已审完结案不重提旧案（services round95 有改仅回归该改）。本轮重点回归 round94/95/96 diff（下方 diff 即 HEAD~3..HEAD=f013d0d..3455f6e）：逐条核对上述改动语义正确、无回归、无同类残留（尤其 cloud sharesGeneration 递增不误杀配置恢复后的正常分享加载且无配置错误不被旧回包覆盖、library fileCount 兜底与错误态/真空三口径自洽、serverai healthState 降 degraded 不误判整服宕机且与副文/计数同口径、settings refreshAll 不回写旧校验且不误清用户新输入、services 弹窗禁用原因与 actionAllowed 一致、photo 双标记不漏报明确过敏原、root-plan2 submitKB guard 不误挡正常提交，parse 门禁测不出的语义编译错：非法break/continue、声明前使用、类型不匹配、占位代码块）；已正确绝不重复改。无 round94/95/96 改动的域写0改确认无回归、不要重提已确认项。
A 遗留项（仅root域）：本地日记草稿仍只存正文无服务端基准版本，syncDiaryDraft 不在 root 可改段内，无法可靠区分未提交修改与服务端更新后旧草稿——能以最小 edits 在可改段内安全修则修，不能就在 summary 说明卡点，绝不强改致误丢草稿。photo 后端无幂等键，防重复仍靠用户核对，不要假装已根治。非 root 域不碰此项。
B 全域真缺陷：本域既有清单仍未落地的真缺陷、状态三态互斥（失败/未知/真空）、计数与列表自洽、重试防重复与触控>=44pt、旧数据不冒充新数据。已落地且正确的绝不重复改、不为凑数改、不做纯审美微调；找不到真缺陷就返回空 edits 并在 summary 说明已核对什么。
C 编译风险：本域现存代码有无 ViewBuilder var+append、可选Bool未写==true、闭包参数省略、发明符号、if let绑定非可选、try?扁平化后可选链、声明前使用、String(format:)类型不对齐、sheet(item:)非Identifiable。
只报真缺陷：能指出具体触发条件与后果。
轻量、流畅、符合苹果设计准则优先，不新增重效果、不叠多层 blur、不加持续动画。修性能只能减负，不得删功能、不得改数据口径。
只用已存在的符号/字段/接口，不发明；缺接口诚实紧凑呈现。学习时长只读自动记录，绝不加手动改入口。余额单位未核对前不换算。集群待命不得写成正在干活。不做医疗诊断。
编译铁律：ViewBuilder里禁止 var 声明后 append 语句；可选 Bool 条件必须写 == true；闭包参数显式写出；
Typo.ui/mono 第二参无标签；禁止 .equatable()/.accessibilityLiveRegion；Button role 只用合法值；
String(format:) 参数类型对齐；@State/@Binding 不改名；sheet(item:) 的 item 须 Identifiable；新 @State 放在已有 @State 附近；
全域查同类编译坑：if let/guard let 绑定非可选、try?扁平化后可选链、声明前使用、UIFont.TextStyle非法成员、发明符号。
输出约束：edits 最多 6 条，每条 old 不超过 700 字且逐字唯一，summary 不超过 400 字且列明剩余未落地项，
JSON 字符串内引号必须转义，不要输出 markdown。宁可少改也不要大段替换。
"""

def task(domain, rel, extra):
    return (IRON + "round97重点：回归 round94/95/96 本文件 diff（下方即 HEAD~3..HEAD=f013d0d..3455f6e）+既有清单未落地真缺陷+编译风险；round93及更早已正确落地的不要重复改。health/services 已审完结案，均不重提旧案。务必只输出合法JSON（引号转义、无markdown、无尾随逗号）。\n" + extra + "\n\n===== 本域 UI 重构方案（节选）=====\n" + section(domain)
            + "\n\n===== round94/95/96 本文件 diff（HEAD~3..HEAD=f013d0d..3455f6e）=====\n" + diff_for(rel))

PARALLEL = [
 ("plan97-health", "Monitor/Views/HealthModuleView.swift",
  ["health-overview", "health-weight-glucose", "photo-recognize"],
  task("04-健康", "Monitor/Views/HealthModuleView.swift",
       "round96本域0改确认无回归；round95本域0改确认无回归；round94本域0改确认无回归；round93本域1改（缺日期记录分段比较置后不挤占前10）重点回归（有日期排序不变、缺日期不挤占、条数与列表口径自洽）；round92本域0改确认无回归；round89本域0改确认无回归；round87 趋势柱去minWidth44+内边距3→1防窄屏7列横向溢出重点回归（窄屏不溢出、柱宽标签可读）；round86本域0改确认无回归；round85本域0改确认无回归；round83本域0改确认无回归（三态口径已核），本轮仅查全域真缺陷与编译风险；round76 loadHealthRecords 已改 ok!=true 不冒充成功（ok==nil 保留旧记录标失败），重点回归其三态口径与体重/血糖一致、无清空旧记录冒充真空；round37本域0改确认无回归；round36底部避让92→120(末尾不被Tab Bar遮挡、不过大留白);round34/35本域各2条parse-fail已revert未落地,勿当已改、如确有真缺陷可用更小更稳的写法重提;重点回归 round27 健康改动(round28/29/30本域0改确认无回归)；原 round26 健康改动(上一条严格早于该日:同日多条不互为上一条、差值口径与latest一致)+round25较上一条差值与latest同口径,round24本域0改确认无回归,并确认 round24/25/26 未改坏：识别历史过滤体重/血糖重复是否误滤正常记录、过滤口径与计数自洽；既有功能：识别历史 health/records 拉取时机/失败与空互斥/排序与条数/可选数值显示、血糖餐后时长只在餐后显示且 note 写入正确不覆盖已有备注、列表 note 显示；以及更早改动有无回归。"), None),
 ("plan97-photo", "Monitor/Views/HealthPhotoView.swift", ["photo-recognize"],
  task("04-健康", "Monitor/Views/HealthPhotoView.swift",
       "round96本域0改确认无回归；round95本域1改（成分/配料双标记取最早行防明确成分降推测）重点回归（双标记先后两种顺序、明确/推测区分不漏报、只取标记行）；round94本域0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round88 配料来源只取标记所在行防后续食物名称误标明确含过敏原重点回归（跨行成分推测提醒不漏报、明确/推测区分）；round87本域0改确认无回归；round86本域0改确认无回归；round85本域0改确认无回归；round83本域0改确认无回归；round82 批量单条保存失败原因写回saveError返回列表仍保留重点回归（失败原因不丢失、成功不误报、返回列表后可达）；round81 返回列表不抹服务端保存失败提示重点回归（失败提示保留时机、成功后清除、不误报成功）；round78 extract/confirm ok!=true+队列代际防旧任务收尾覆盖x4重点回归（代际递增时机、旧任务收尾不覆盖新队列状态、ok 三态）；round42重试中禁移除防索引移位误报(重试中移除禁用态、完成/失败恢复、不误删他项)；round41单张重试挂recognitionTask可取消；round37移除入队清过期超量提示(queueNotice清理时机、不误清新提示)+重试中禁批量保存(retryingBatchIndex禁用态、完成/失败恢复、无障碍)；重点回归 round24/25/26 拍照识别改动：字段不填示例值、血糖情境不擅定、过敏明确/推测区分、部分失败可重试、保存去向、round22保存后队列未空回选图不静默丢弃且不重复保存；round23批量保存中禁关闭防后台写库(isBatchSaving禁用关闭是否误挡保存完成/失败后关闭、关闭禁用态无障碍)；round24重新选图确认文案补清空队列+round25重新选图实际清空队列与文案一致(queue/queueNotice清空时机、取消不清空、清空后不残留旧图保存)；round27单张重试挂recognitionTask取消生效+手动填写校验错误展示、round28本域0改、round29并发选图队列上限复查(上限口径与提示一致、不误挡正常选图)+重试中禁清空(重试完成/失败后恢复、禁用态无障碍)；round30超量选图失败补位(补位不超上限、不重复入队)+取消不称识别失败(取消/失败/未知三态互斥)+单位清空校验(HealthPhotoFormat.defaultUnit口径、清空不误存)；round36本域0改确认无回归；round34取消前已返回结果保留(取消/已返回/失败三态互斥、cancelRequested复位)+手动填写清错注释(注释与实际清错逻辑一致,勿只改注释凑数);round36本域0改确认无回归；不要重复加识别历史。"), None),
 ("plan97-library", "Monitor/Views/LearningLibraryView.swift",
  ["anki-channel", "learn-course-kb"],
  task("03-学习", "Monitor/Views/LearningLibraryView.swift",
       "round96本域1改（刷新失败仍展示旧文件时fileCount摘要按实际展示文件数兜底）重点回归（计数与列表/错误态自洽、不误报总数）；round95本域1改（摘要fileCount不小于已加载文件数防计数矛盾）重点回归（fileCount/已加载/错误态三口径自洽、不误报总数）；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round87本域0改确认无回归；round86本域0改确认无回归；round85 文件预览补原始文件名防非中文名统一未命名重点回归（name显示口径、不与标题重复误导）；round83本域0改确认无回归；round81 刷新已有文件继续显示防闪空+重试防连点x2重点回归（刷新期旧文件保留、失败不清空、重试禁用态恢复）；round80 UNSUPPORTED_TYPE专用文案+文件错误重试去重x2重点回归；round79 单库 ok==false 无 error 改失败文案与 libraries 分支一致重点回归（未知/真空/失败三态）；round78 库级 ok 未知文案重点回归（未知/真空/失败三态互斥）；round77 singleLibrary 分支与文件预览 ok!=true 不冒充成功重点回归；round37计划重试在途防重复(重试禁用态、失败保留旧计划、触控>=44pt)；重点回归 round24/25/26：知识库搜索四态互斥、Anki 状态与重试、缺失指标不显示假0、学习时长无手动改入口；round22文件失败不误报无资料+重复选库不重载是否误挡正常刷新；round23重复选库清搜索残留(clearKBSearch是否误清正常搜索)+缓存概览不冒充更新时间(时间口径诚实)；round24重复选当前库不误清搜索+round25重复选当前库不清搜索框(与round23切不同库清残留口径不矛盾)+语言频道缺状态不冒充连接失败(缺状态/未知/失败三态互斥)+Anki改最近检查于(时间口径诚实、不冒充更新时间)；round26重复选当前库不清搜索；round27自动恢复切库同步清搜索框(恢复时机不误清用户新输入)；round28/29本域0改；round30自动恢复切库不误清加载期新输入(加载期输入保留、恢复后搜索口径自洽)+清单刷新失败保留旧库选中态(失败不误报无库、选中态不丢、重试入口保留);round34文件不再静默截断前3+截断提示计数真实(全量列表性能/行数、files.count<total口径、提示不误报)；round35 Anki头部与正文三态一致(头部状态与正文空/错/未知不矛盾)+计划刷新失败44pt重试(触控>=44pt、失败保留旧计划、重试防重复)；round36 review非空ok为nil头部与正文连接异常一致(ok nil/true/false三态、头部正文不矛盾)。"), None),
 ("plan97-dtnative", "Monitor/Views/DeepTutorNativeView.swift",
  ["learn-course-kb", "learn-plan-deeptutor"],
  task("03-学习", "Monitor/Views/DeepTutorNativeView.swift",
       "round96本域0改确认无回归；round95本域0改确认无回归；round94本域 0改确认无回归；round93本域1改（无真实详情不标记已加载保留可重试失败态）重点回归（已加载标记置位时机、失败可重试、真详情加载与loadedDetail快照口径自洽）；round89 详情成功后存本地快照loadedDetail防共享store.courseDetail被他课在途回包覆盖串课+onDisappear清快照重点回归（快照置位/清除时机、他课回包不覆盖、本课详情口径自洽）；round87本域0改确认无回归；round86 详情请求代次detailRequestID防旧请求回写/串课+去.task重复加载x4重点回归（代次递增时机、旧请求丢弃、去.task后onAppear加载不丢不重复、loadedCourseID口径自洽）；round85 共用courseDetail被他课覆盖后返回本课重拉防串课详情(onAppear/onDisappear,loadedCourseID口径)重点回归；round83 详情重试只看isLoadingDetail不被共享isLoading误禁重点回归（isLoadingDetail置位/复位、重试禁用态恢复、多详情并发不互相干扰）；round81 详情加载态收敛本请求在途去共享isLoading干扰x2重点回归（本请求在途标记置位/复位、多详情并发不互相干扰、失败重试可达）；round80 详情加载态以本请求在途为准+重试清旧失败标记x3重点回归；round79 课程编号缺失不传空 courseID 给待答卡+头部口径一致x3重点回归；round78 空 courseID 不发必败请求+知识点 ID 缺失文案重点回归；round37本域0改确认无回归；重点回归 round27/28 下方代码段改动(round29/30本域0改确认无回归)：round28共享error重试收敛页级横幅+文案中性(横幅唯一、重试可达、归属诚实)；round26子入口课程名统一resolvedTitle规范化(各子入口口径一致、不误改非TOPIK课程名)+共享error不误称课程/对话刷新失败(actionInfo/failure.message归属诚实)；round25课程名TOPIK规范化统一+共享error不误称概览旧数据(exec.result/error归属诚实、概览旧数据与错误互斥)；既有异常/旧数据/指标失败态、0互动文案与主按钮口径；round36底部避让92→120(末尾不被Tab Bar遮挡、不过大留白)。"), (1200, 2000)),
 ("plan97-dtstudy", "Monitor/Views/DeepTutorStudyView.swift", ["learn-question"],
  task("03-学习", "Monitor/Views/DeepTutorStudyView.swift",
       "round96本域0改确认无回归；round95本域0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round87 换一题/空态出题先清旧草稿防同questionID误提交旧答案x2重点回归（清草稿时机不误清本題作答、selectedOptionIndex/textAnswer/draftQuestionID口径）；round86本域0改确认无回归；round85本域0改确认无回归；round83 草稿键加课程ID防跨课程同questionID误带旧答案重点回归（草稿键口径、换课程/换题清空不误清本课程草稿、trimmedCourseID口径）；round80 下一题同questionID清旧草稿防误提交重点回归（换题/同题口径不误清正常草稿）；round78 本域已审完 load/submit/next/hint/skip ok==nil 不冒充成功x5，重点回归其三态口径与防重复一致；本轮仍只输出合法 JSON（引号转义、无 markdown）；round37本域0改确认无回归；重点回归 round31正确项已匹配不重复标绿(正确项/已选/答错颜色与标记互斥)+判分无障碍文字状态(不只靠颜色、VoiceOver可读)+round30答对已选不误标危险色(答对/答错/已选未提交颜色语义互斥、无障碍不只靠颜色)；不改题目逻辑；查提交防重复与禁用态。"), None),
 ("plan97-cloud", "Monitor/Views/CloudDriveView.swift", ["infra-cloud"],
  task("05-基础设施", "Monitor/Views/CloudDriveView.swift",
       "round96本域1改（无配置loadShares提前返回前递增sharesGeneration防在途旧请求回写覆盖无配置错误）重点回归（递增不误杀配置恢复后正常加载、无配置错误保留、sharesLoading复位）；round95本域1改（无API配置提前返回复位sharesLoading）重点回归（无配置不永久加载、错误文案与真空三态互斥、配置恢复后可重试）；round94本域2改（分享加载提示只由sharesLoading驱动防单独刷新文件列表误报正在加载分享+sharesLoading初始true防首次进入闪暂无分享）重点回归（初始true不误报永久加载、加载结束/失败后复位、加载/失败/真空三态互斥、单独刷新文件不串扰分享态）；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round87本域0改确认无回归；round86 分享独立sharesLoading态+刷新清旧sharesError防加载/失败串态x3重点回归（sharesLoading置位/复位、sharesError清时机不误清新失败、加载/失败/真空三态互斥）；round85 分享失败错误优先于文件加载态不被正在加载分享盖住重点回归（sharesError优先口径、真分享加载中仍显示加载、失败与加载三态互斥）；round83 loadShares返回Bool仅本次刷新真成功才解除分享锁x4+文件列表ok=false保留旧列表不误报空目录重点回归（Bool返回口径、刷新失败保留锁、旧列表保留与真空三态互斥）；round82 待核对上传行刷新成功未见同名保留不静默撤下+主页面/详情页解除分享锁前先刷新分享列表失败保留保护x3重点回归（刷新顺序、失败保留锁、不诱导重复创建/上传）；round80 未知字符串布尔不解码false防active误报已失效重点回归；round79 主页面补分享待核对解除入口防全局锁死重点回归（解除入口可达、不误清真待核对、不诱导重复创建）；round37本域0改确认无回归；重点确认云盘三处编译修复（round14 落地、后续已回归、CI421 已绿、CI424/426 success、CI427 in_progress）(CDFileItem/CDShareItem 删冗余 let lossy、sources 单层 ?.compactMap)语义不变且无同类残留写法；回归 round24/25/26：容量口径、上传工具行、面包屑、进度与重试诚实状态；round23上传中禁切来源/跳目录(busyText/禁用态是否误挡上传完成恢复)+切目录清旧items(不闪旧目录文件、不误清新目录)+分享无链接改核对防重复创建(store.isConfirming/核对文案诚实)；round24上传结果未确认改刷新核对防重复上传(uploadFailures/刷新核对不误报成功)+分享无链接指路关页核对;round25分享无结果不先亮绿色成功+指路我的分享核对(成功色只在真成功、核对指路不诱导重复创建)；round26上传先清旧成功横幅+未确认行改结果待核对+面包屑44pt宽；round27分享无可用链接不亮绿色成功+仅提取码不称已创建+批量部分失败清整批成功横幅；round28本域0改；round29上传缺ok=true不报成功转核对(缺字段/未知与真失败三态互斥、不诱导重复上传、核对指路诚实)；round30照片批量未确认与真失败分离不亮绿色成功(未确认/失败/成功三态互斥、计数自洽、不诱导重复上传)；round31分享列表ok缺失不清空误报空态(ok缺失/真空/失败三态互斥、旧列表保留、CDShareListResponse.ok口径)；round34刷新核对成功才删待核对行(store.errorText==nil才删、刷新失败保留行可再核对、不诱导重复上传)；round35上传网络异常改结果未确认防重复上传(异常/未确认/真失败三态互斥、CDActionExecute.status口径)+空share_url不遮有效url(空串与nil同口径、不误报无链接)+execute失败状态不报成功(CDError.message归属诚实);round36 revokedAt非空强制已失效不计有效数(revokedAt/expiresAt口径、有效计数自洽、已失效不误报可用)；不改上传/下载逻辑。"), None),
 ("plan97-serverai", "Monitor/Views/ServerAIView.swift",
  ["infra-dispatch-ai", "infra-server", "services-alerts"],
  task("05-基础设施", "Monitor/Views/ServerAIView.swift",
       "round96本域1改（healthState与核心非ok同口径，核心unknown/disabled标题降degraded）重点回归（标题/副文/计数同口径、不误判整服宕机）；round95本域多改（已返回核心非ok不让概览回退计数冒充全正常+概览已停数提示+总数未知副文限定已返回）重点回归（核心计数与列表自洽、总数未知/截断/全量三态互斥、不误判整服宕机）；round94本域 0改确认无回归；round93本域2改（总数未知副文限定已返回范围+healthState保留概览失败数且不用不完整条数判整服宕机）重点回归（总数未知/截断/全量三态互斥、失败数口径与列表自洽、不误判整服宕机）；round92本域5改（服务总数缺失不冒充全量、核心计数回退概览、已返回标注、搜索与展开文案限定已返回范围）重点回归（总数缺失/截断/全量三态互斥、计数与列表自洽）；round89本域0改确认无回归；round87 截断时健康提醒标至少+搜索无匹配改已返回服务中无匹配x2重点回归（至少只在真截断出现、servicesTruncated口径）；round86 本域4 edits重点回归（逐条核diff语义、计数与列表自洽、三态互斥、截断标注诚实）；round85 服务截断limit50时非核心失败数标至少不冒充全量重点回归（至少标注只在真截断出现、未截断不误标、计数与列表自洽）；round83 服务截断limit50时用服务端总数作分母+核心计数截断不冒充完整x2重点回归（servicesStats分母口径、截断标注诚实、核心计数与列表自洽）；round79 服务列表已加载标记区分真空与未获取x4重点回归（已加载标记置位时机、真空/未获取/失败三态）；round78 dispatch/resources/余额 ok 残留收口x4重点回归（ok 三态、余额单位不换算）；round48本域第一行字体修饰已补回与第二行一致,确认大字体不挤压;round37告警明细失败沿用概览活跃告警数(store.summary.error口径、明细失败不显示假0、与概览计数自洽)；重点回归 round24/25/26：阈值进度只用已有数值、AI资源三格与未知清单、告警计数与列表自洽、无假按钮；round22服务空三态(空/错/未知)互斥；round23本域0改；round24健康与非核心失败按服务列表实算+round25核心服务数字与副文按服务列表实算(store.services/core/status口径与列表一致、无服务时不误报健康、副文数字自洽)；round26健康标题与coreServiceCounts同口径；round27/28/29/30本域0改；round31健康标题按服务列表warn/degraded实算(标题与列表/计数同口径、无服务不误报健康)。"), None),
 ("plan97-services", "Monitor/Views/ServicesView.swift", ["services-alerts"],
  task("05-基础设施", "Monitor/Views/ServicesView.swift",
       "round96本域0改确认无回归；round95本域1改（弹窗禁用原因按不在最新列表/刷新失败/写网关未开/未知分开写）重点回归（原因与actionAllowed口径一致、正常启停不误挡、弹窗内状态变化后原因更新）；round94本域1改（确认弹窗停留期间actionAllowed失效补禁用原因说明，目标已不在最新列表/状态或策略已变化分开写）重点回归（禁用原因与实际拦截口径一致、正常启停不误挡、弹窗内状态变化后原因更新）；round93本域3改（详情页目标已不在最新列表提前禁用启停并写明原因+execute起始复查actionAllowed堵竞态）重点回归（禁用原因诚实、正常启停不误挡、execute复查与actionAllowed口径自洽）；round92本域1改（目标服务已从最新成功列表消失禁止沿用旧快照执行启停）重点回归（拦截不误挡正常启停、列表刷新后口径自洽）；round89本域0改确认无回归；round87本域0改确认无回归；round86本域0改确认无回归；round85本域0改确认无回归；round81本域已审完0改结案（筛选/计数/三态/危险操作确认无误）不重提，仅查全域真缺陷与编译风险；round83本域0改确认无回归；round39已修CI433/434/435编译错误 ServicesView.swift:171（let identifier+isEmpty，原始unit/id仍只在折叠内显示），确认语义不变、无同类条件绑定非可选残留；重点回归 round24/25/26：chips筛选只按已有字段、异常优先排序、详情与危险操作降级、计数颜色语义；round22操作成功后关弹窗防重复执行是否误关失败态；round23错误与加载三态互斥(ATEemptyInline/错误与loading不同时出现、重试入口保留)；round25/26/27/28/29/30本域0改确认无回归；round36 degraded拆独立部分异常筛选+排序次级+未登记单元原始unit/id折叠内显示主标签中文序号(degraded/failed/down筛选互斥、计数与列表自洽、排序异常优先、原始unit/id只在折叠内不主屏上屏)。"), None),
 ("plan97-settings", "Monitor/Views/SettingsView.swift",
  ["settings-appearance", "settings-notify", "settings-account", "settings-token"],
  task("06-设置", "Monitor/Views/SettingsView.swift",
       "round96本域1改（refreshAll期间用户新输入地址/令牌后不回写旧校验成功结果）重点回归（不误清新输入、正常校验结果仍回写、未保存判定自洽）；round95本域0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域2改（地址清空也算未保存更改、空配置按默认地址比较）重点回归（未保存判定不误报、默认地址口径与实际请求一致）；round89本域0改确认无回归；round87本域0改确认无回归；round86本域0改确认无回归；round85本域0改确认无回归；round83本域0改确认无回归；round81 旧校验失败回包不覆盖重置后新状态重点回归（代次/快照口径、重置后新状态不被旧回包覆盖）；round80 校验配置快照防旧请求覆盖重置x2重点回归；round37本域0改确认无回归；重点回归 round31恢复通知未知值不误称不通知(recoveryNotify未知/开/关三态互斥、文案诚实)；确认未改坏：设置页 bottom padding 120 后末尾内容是否仍被 Tab Bar 遮挡、120 是否过大留白；既有：外观单选与预览只用已有状态、预算进度层级、通知折叠、版本去重、危险操作确认;round34夜间规则未获取称暂未获取(quietHours nil/neverSilenced含mem_low/不含三态互斥、map闭包类型正确)；round35外部重置清地址同步默认地址(ServerConfig.defaultBaseURL口径、重置后输入框与实际地址一致、不误清用户新输入)；round36外部重置onChange旧值匹配防覆盖新输入(旧值匹配才同步、新输入不被覆盖)。"), None),
 ("plan97-backup", "Monitor/Views/BackupSettingsView.swift", ["settings-account"],
  task("06-设置", "Monitor/Views/BackupSettingsView.swift",
       "round96本域0改确认无回归；round95本域0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域3改（自动冷却只由备份/去重成功清、预览等普通成功不再误清）重点回归（冷却清除口径、真成功清冷却不误挡、失败文案诚实）；round89本域0改确认无回归；round87本域0改确认无回归；round86本域0改确认无回归；round85本域0改确认无回归；round83 自动备份冷却独立时间戳手动失败不污染x6重点回归（冷却时间戳独立、手动失败不触发冷却、自动成功清冷却、冷却期内文案诚实）；round81 状态刷新失败不再污染自动备份失败冷却x2重点回归（冷却只由自动备份失败触发、手动刷新失败不污染、成功清冷却口径）；round80 状态请求代次失效丢弃旧回包+忙时等补刷完成+退出作废旧请求x6重点回归（代次递增/复位、旧回包不回写、补刷不丢）；round79 刷新在途合并排队补刷防旧 GET 回写x2重点回归（在途合并、补刷不丢、旧 GET 不回写新状态）；round37本域0改确认无回归；重点确认 CI411 修复（round15 落地、round16/17 已回归、CI421 已绿、CI424/426 success、CI427 in_progress） BackupSettingsView:89 raw.value（try? 扁平化后非可选）语义不变、无同类 ?. 残留；回归备份呈现改动(round22无备份横幅去重不误藏真实警告、round27/28/29/30本域0改)与剩余 P0/P1。"), None),
 ("plan97-lifeos", "Monitor/Views/LifeOSViews.swift",
  ["plan-items", "settings-budget"],
  task("02-计划", "Monitor/Views/LifeOSViews.swift",
       "round96本域0改确认无回归；round95本域0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round87本域0改确认无回归；round86 restoreTodo跨日撤销归一loadedDay防昨日项塞当日落盘重点回归（跨日归一口径、当日项不丢、落盘日期正确）；round85本域0改确认无回归；round83本域0改确认无回归；round80 String(format:) %d类型对齐重点回归；round79 本域已审完 0 改确认无误，不要重提；round37本域0改确认无回归；重点回归 round35 HealthKit读取失败与真无数据三态区分(healthNote口径、读取失败不显示假0/假环、与真无数据/未知互斥)；round30 Anki ok未知不称暂无(ok未知/真空/失败三态互斥、不显示假0)+round29 改动(学习环三态回退:无数据/未知/真0三态互斥不显示假环+余额获取失败:失败与0余额/未知互斥、balanceError归属诚实、单位不换算)+round26本周字段全缺改明细暂未获取+round25周字段与新闻列表nil未知不误报无记录；确认未改坏：卡级单一 confirmationDialog 绑定，pending 项绑定/取消清空/删错行风险；预算进度只用已有数值、计划条目完成态与删除降级；round36余额与balanceError并存不吞失败(有余额+失败提示并存、失败不显示假0、单位不换算)。"), None),
 ("plan97-trending", "Monitor/Views/TrendingView.swift", ["kb-trending"],
  task("02-计划", "Monitor/Views/TrendingView.swift",
       "round96本域0改确认无回归；round95本域0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round87本域0改确认无回归；round86本域0改确认无回归；round85本域0改确认无回归；round83本域0改确认无回归；round81 仅成功置hasLoadedOnce防失败后不再自动加载重点回归（失败可再自动加载、成功不重复请求、手动刷新不误挡）；round37本域0改确认无回归；重点回归 round30已加载补44pt手动刷新(触控>=44pt、刷新防重复、失败保留旧列表)+真实时间只用已有字段、条目行数、热度有值才显示、四态互斥；round24热榜hasLoadedOnce防重复请求(store.hasLoadedOnce是否误挡手动刷新/失败后重试)。"), None),
 ("plan97-overview", "Monitor/Views/OverviewView.swift",
  ["infra-server", "services-alerts"],
  task("01-总览与导航", "Monitor/Views/OverviewView.swift",
       "round96本域0改确认无回归；round95本域0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round88 有缓存任务时去刷新失败叠加警示重点回归（警示仅value==nil且真失败出现、无缓存失败分支保留、三态互斥）；round87本域0改确认无回归；round86 优先级警示仅value==nil且真失败出现重点回归（有缓存不叠警示、无任务空态互斥、真失败才显）；round85 无缓存任务时优先级读取失败补紧凑警示重点回归（只在无缓存且真失败出现、有缓存不叠警示、与无任务空态互斥）；round83本域0改确认无回归；体征四格 round78 已核对确认无误不要重提；round77额度卡三态去元数据误判x5重点回归；round54 ServicesCard摘要已停/已停用分别计数次级文案已落地，重点回归其计数与列表自洽；round37额度统计加载/失败/无数据三态(isLoading/hasLoadedOnce口径、三态互斥、不显示假0)；重点回归 round24/25/26：次级区块真实数据或紧凑空态、下拉刷新无闪烁、状态自洽；round24仅已停停用改次级色(颜色语义与计数一致、异常仍醒目)；round26已停停用排最后不挤异常+已停用文案区分；round27已停已停用分别计数文案；round28本域0改；round29已停已停用次级色(StatusPalette.color语义与异常醒目不矛盾)+文案集中定义(各处引用同一定义无残留硬编码矛盾)+摘要删另有(摘要数字与列表自洽)；round30本域0改确认无回归。"), None),
 ("plan97-dispatchviz", "Monitor/Views/DispatchVizView.swift",
  ["infra-dispatch-ai", "cluster-standby"],
  task("05-基础设施", "Monitor/Views/DispatchVizView.swift",
       "round96本域0改确认无回归；round95本域0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round87本域0改确认无回归；round86 横轴刻度23→24对齐domain重点回归（刻度与hour<24钳制自洽、末点不越界）；round85本域0改确认无回归；round83 横轴上限23→24对齐hour<24重点回归（横轴刻度与hour钳制自洽、末点不越界不截断）；round82 hour限0..<24防曲线点越界+近7天先按日期升序再取最近7条防乱序旧日冒充x2重点回归（钳制/排序口径、日期标注自洽）；round81 ISO hour解析防曲线点越界+近7天先取最近7条防旧数据冒充x2重点回归（hour越界钳制/丢弃口径、最近7条排序与日期标注自洽、旧数据不冒充）；round42异常筛选纳入全部needsAttention(筛选计数与needsAttention口径自洽、不漏非超时异常)；round43确认跨天起止均带日期同日不重复、无剩余P0/P1；round36异常筛选纳入全部needsAttention(needsAttention与超时/等人工口径、筛选计数自洽、不漏非超时异常)；重点回归：Agent筛选(round27本域0改)只按已有字段、聚合真实一致、异常置顶折叠；round24更新与入队跨天补日期+小时积分图ForEach id唯一；round28小时积分去重稳定id(CumulativePoint id=hour去重不误丢同小时真实点)+时间区间同日不重复跨天补日期；round29/30本域0改；round31跨天区间起止均补日期(dayClockFormatter/clockFormatter口径、同日不重复)+同小时去重合并非空值(不误丢真实点、合并口径自洽)；集群待命不得写成正在干活。"), None),
 ("plan97-theme", "Monitor/Design/Theme.swift", ["overview-empty"],
  task("01-总览与导航", "Monitor/Design/Theme.swift",
       "round96本域0改确认无回归；round95本域0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round87本域0改确认无回归；round86本域0改确认无回归；round85本域0改确认无回归；round83本域0改确认无回归；round37本域0改确认无回归；重点确认 CI413 修复（round17 落地、CI421 已 success、CI424/426 success、CI427 in_progress）Theme UIFont.TextStyle caption1/title1 合法成员语义不变、无 .caption/.title 非法成员残留在 UIFont.TextStyle 语境（Font.TextStyle 有 caption/title 勿误改 SwiftUI 语境）；回归色板数值(round27/28/29/30本域0改)：深色对比、只调数值不改签名；round34停用改非活跃色+暂停图标(disabled与down/failed颜色图标语义分离、label文案自洽、各调用处不误用)；round35本域0改确认无回归;查同类 Font.Weight rawValue / Font.TextStyle 转 UIFont.TextStyle 非法写法残留（CI412 教训）。"), None),
]
ROOT_CHAIN = [
 ("plan97-root-store", "Monitor/Views/SuperAppRootView.swift", ["plan-items"],
  task("02-计划", "Monitor/Views/SuperAppRootView.swift",
       "round96本段0改确认无回归；round95本段0改确认无回归；round95本段2改（知识库分类picker补44pt+submitKB防重复guard）重点回归（guard不误挡正常提交、提交中重复点不重复加入、picker触控>=44pt不挤压布局）；round95本段0改确认无回归；round95本段0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round87本域0改确认无回归；round86本域0改确认无回归；round85 removeGenerated异常/超时也load(force:true)校准防已删条目残留重点回归（异常/超时/未确认三路都校准、强制重拉不误覆盖新状态）；round83 removeGenerated改load(force:true)防旧响应回写已删条目重点回归（强制重拉不误覆盖新状态、移除后列表口径自洽）；round81 明日生成跨午夜按完成时当前日标注重点回归（跨午夜日键口径、生成日与标注日一致、不重复生成覆盖）；round80 知识库写失败/配置异常/明日生成未确认或异常强制重拉校准x4重点回归（强制重拉不误覆盖新输入、失败保留旧数据）；round79 配置保存后强制 load 校准+移除未确认强制重拉x2重点回归；round78 本段重点回归：loadGoalsAndKB 非法 break+占位 do 块改 if/else（保留旧目标、不阻断 KB、无语义编译错残留）+tomorrowKey 日历加一天+生成日键锁定+目标写失败重拉校准；round43日键公历POSIX已落地(gregorian+en_US_POSIX)，确认格式锁定不影响正常日键、与tomorrowKey口径一致；只查下方代码段(PlanToday/PlanStore)：既有 generatedItems 与 CodingKeys 是否漏掉原有字段导致解码失败、旧响应无 generated_items 时是否兼容、generate/generateTomorrow 后 lastGeneratedItems 填充与 load 覆盖顺序、removeGenerated/dismiss 状态一致性；重点回归 round26 本段改动(loadSeq防旧load覆盖、生成后load(force:)强制刷新)+round27旧load失败不覆盖新error+post失败load(force:)校准；round28/29/30本段0改确认无回归；确认未改坏 generateTomorrow generated 声明前使用修复后声明顺序/作用域正确、无同类声明前使用残留（try?扁平化后可选链、UIFont.TextStyle 非法成员同类坑一并查），且未改坏 tomorrowKey 跨午夜：生成时刻与 day 字段口径、午夜前后重复生成/覆盖、时区与日期格式化一致。"),
  (2260, 2909)),
 ("plan97-root-plan", "Monitor/Views/SuperAppRootView.swift",
  ["plan-items", "plan-diary-goals", "kb-trending"],
  task("02-计划", "Monitor/Views/SuperAppRootView.swift",
       "round96本段0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round87本域0改确认无回归；round86本域0改确认无回归；round85 今日入口共用保存失败判定+跨日切换保留未提交清空不丢弃重点回归（判定与plan2同口径、跨日未提交保留时机）；round81 下拉刷新强制重拉+日记有正文缺updatedAt显示已写x2重点回归（强制重拉不误覆盖草稿、已写/未写/保存失败三态互斥）；round80 刷新重试强制重拉+跨日切换前旧日草稿落盘防覆盖丢失x3重点回归；round43本域日键公历POSIX已落地确认无回归；round37双confirmationDialog收敛卡级单一(pendingDeleteItem与pendingGeneratedRemoval同PlanItem、presenting绑定唯一、取消/完成清空、不删错行)；只查下方代码段(PlanOverviewModuleView 前段)：重点回归 round35未保存日记草稿不误报已写(diarySaveAttempted同struct作用域、草稿/已保存/保存失败三态互斥)；round30 autoEnabled未知不称不会自动生成(未知/开/关三态互斥、文案诚实)+round29 今日计划确认框收敛卡级单一presenting(presenting绑定唯一、取消/完成清空、不删错行、与既有confirmationDialog不叠加)；AI生成确认卡文案诚实(已加入可移除)、逐条移除防重复与触控、全部保留只清卡、卡级单一 confirmationDialog 的 pending 绑定与删错行/取消后残留、目标/知识库详情 sheet 与原确认删除按钮不互相遮挡、详情字段不编造进度。"),
  (2910, 3559)),
 ("plan97-root-plan2", "Monitor/Views/SuperAppRootView.swift",
  ["plan-diary-goals", "kb-trending"],
  task("02-计划", "Monitor/Views/SuperAppRootView.swift",
       "round96本段0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本段2改（保存确认成功必清失败标记、在途新草稿由drafts比对保留、submittedDay与saveDiary dayKey同口径）重点回归（三态互斥、在途改字不丢）；round89本域0改确认无回归；round87本域0改确认无回归；round86本域0改确认无回归；round85 抓修round84回归:diarySaveAttempted恢复仅确认保存成功才清、真失败保留标记显保存失败、在途改字新草稿保留,重点回归三态互斥；round84保存在途改字成功清标记与此同口径一并核；round83本段0改确认无回归；round37保存中不误报保存失败+成功清尝试标记(diarySaveAttempted/isSavingDiary口径、保存中/失败/成功三态互斥)；只查下方代码段(PlanOverviewModuleView 后段)：重点回归 round35改日记清旧保存失败标记(改动清标记时机、不误清新失败、diarySaveAttempted口径)；round36保存在途改字不清保存失败标记(plan.isSavingDiary口径、保存中改字与失败标记三态自洽)；round30目标删除确认收敛卡级单一presenting(PlanGoal Identifiable、presenting绑定唯一、取消/完成清空、不删错行、与今日计划确认不叠加)；目标/知识库行可点与菜单共存、sheet 关闭与无障碍、source 英文枚举不上屏、空内容诚实呈现。"),
  (3560, 4099)),
 ("plan97-root-modules", "Monitor/Views/SuperAppRootView.swift",
  ["learn-plan-deeptutor", "cluster-standby", "settings-budget"],
  task("01-总览与导航", "Monitor/Views/SuperAppRootView.swift",
       "round96本段0改确认无回归；round94本域 0改确认无回归；round93本域0改确认无回归；round92本域0改确认无回归；round89本域0改确认无回归；round87本域0改确认无回归；round86本域0改确认无回归；round85本域0改确认无回归；round83本段0改确认无回归；round80 Anki统计四态互斥防overview错误掩盖不可用重点回归；round79 Anki 统计未上报/不可用/ok 未知细分重点回归（三态互斥、不显示假0）；round78 ageText 钳非负重点回归；round42 DeepTutor详情缺失后续读取失败称读取失败不误称状态未知(失败/未知/真空三态互斥)；round37 DeepTutor首次读取失败与状态未知区分(hasLoadedOnce口径、失败/未知/真空三态互斥)+心跳年龄不误称已超时(ageText口径、不为负)；只查下方代码段(Learning/Settings/Cluster)：重点回归 round31排队等待随心跳推进(cluster.fetchedAt/heartbeatNow/ageText口径诚实、不冒充正在干活、等待时长不倒退误报)+round30删云盘常驻空占位卡(不误删真实入口/空态)+预算%d类型对齐(String(format:)参数类型、数字口径不变)+最近调用随心跳推进(cluster.fetchedAt/heartbeatNow口径诚实、不冒充正在干活)；集群待命不冒充干活、预算只用已有数值、学习时长无手动改入口;round34云盘reachable未上报称状态未知+未知配额用—(reachable Bool?三态:在线/不可达/未上报互斥、isReachable口径、—与0不混)；round35心跳计时防倒退(ageText不为负/不倒退误报、heartbeatNow口径)+云盘底部避让92→120(末尾内容不被Tab Bar遮挡、120不过大留白)；round36最近调用ageText统一不为负(ageText同ClusterStatusPanel、负值钳制不误报未来)。"),
  (1136, 2259)),
]

def root_chain():
    return [s.call(r) for r in ROOT_CHAIN]

if __name__ == "__main__":
    workers = len(PARALLEL) + 1
    print(f"ROUTES plan-impl97 parallel={len(PARALLEL)} root-chain={len(ROOT_CHAIN)} workers={workers}", flush=True)
    t0 = time.time(); results = []
    with ThreadPoolExecutor(max_workers=workers) as ex:
        futs = [ex.submit(s.call, r) for r in PARALLEL] + [ex.submit(root_chain)]
        for fu in as_completed(futs):
            r = fu.result()
            results.extend(r if isinstance(r, list) else [r])
    print(f"DONE {time.time()-t0:.0f}s peak={s.peak} applied={sum(r[1] for r in results)} skipped={sum(r[2] for r in results)}", flush=True)
    for r in sorted(results):
        print(r, flush=True)
