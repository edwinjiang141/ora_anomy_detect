---
name: src Oracle SQL 异常检测分析
overview: 对 `src/` 下基于 Oracle Data Mining（ODM）与 AWR/OEM 指标的 SQL 级异常检测方案进行架构梳理：数据层、预处理、偏度/ESM/SVM 组合逻辑、输出表与运维脚本，并列出风险与改进方向。
todos:
  - id: confirm-scope
    content: 与用户确认后续目标（重构/迁移/修 bug/文档/调度）
    status: pending
  - id: optional-hardening
    content: 若继续开发：核对 network while 循环 delete 表名、ddl 缺分号、动态模型清理策略
    status: pending
isProject: false
---

# `src/` Oracle SQL 异常检测代码分析报告

## 1. 目录定位与总体架构

`[src/](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src)` 是一套**在 Oracle 数据库内运行**的 PL/SQL + SQL 脚本集合，面向 **Top SQL 指标的时间序列与单点异常检测**，并扩展了 **网络指标** 与 **AWR 辅助** 能力。

**核心思想（三层组合）：**

1. **数据准备**：从 `top_sql_data` 累积快照计算 **增量（delta）** 写入 `top_sql_delta_data`；在样本不足时用 **AWR 历史** 补全（`top_sql_delta_data_awr`）。
2. **分布与时序刻画**：对每个 `(dbid, inst_id, sql_id, plan_hash_value)` 分别调用
  - **偏度统计（Skew）**：通过 Oracle Data Miner 的 `ODMR_UTIL` 对采样数据做探索统计，得到 skew / std / avg，写入 `[topsql_skew_data](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ddl_table.sql)`。
  - **指数平滑（ESM）**：`DBMS_DATA_MINING` 建 **TIME_SERIES** 模型，从预测视图 `DM$VP`* 取 **置信带上下界**，写入 `[topsql_esm_data](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ddl_table.sql)`。
3. **离群点分类**：**One-Class SVM（`algo_support_vector_machines`，无 target）**，对每个 SQL 建模型 `SVMO_TOPSQL_DETECT_*{dbid}{inst_id}{sql_id}{plan_hash_value}`，用 `PREDICTION(...) = 0` 标识离群类，再结合 **ESM 上界、3σ、与实例级 DB_CPU 占比** 等规则决定是否落结果表。

```mermaid
flowchart LR
  subgraph ingest [数据采集]
    OEM[OEM SQL_METRICS 等]
    top_sql_data[top_sql_data]
  end
  subgraph pre [预处理]
    ORA_PRE[ORA_PRE_DEAL_SQLDATA]
    delta[top_sql_delta_data]
    awr_delta[top_sql_delta_data_awr]
  end
  subgraph stats [统计与序列模型]
    SKEW[ORA_TOPSQL_SKEW_*_MODEL]
    ESM[ORA_TOPSQL_ESM_*_MODEL]
    skew_tbl[topsql_skew_data]
    esm_tbl[topsql_esm_data]
  end
  subgraph detect [SVM 检测]
    RUN[ORA_RUN_DETECT_*_MODEL]
    svm[SVMO_TOPSQL_DETECT_*]
    result[topsql_*_result]
  end
  OEM --> top_sql_data
  top_sql_data --> ORA_PRE
  ORA_PRE --> delta
  ORA_PRE --> awr_delta
  delta --> SKEW
  delta --> ESM
  awr_delta --> SKEW
  awr_delta --> ESM
  SKEW --> skew_tbl
  ESM --> esm_tbl
  skew_tbl --> RUN
  esm_tbl --> RUN
  delta --> RUN
  RUN --> svm
  svm --> result
```



---

## 2. 关键数据对象（`[ddl_table.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ddl_table.sql)`）


| 类别   | 表/视图                                                                      | 作用                                                               |
| ---- | ------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| 原始   | `top_sql_data` / `top_sql_data_his`                                       | 按采集时间的 SQL 级累计指标                                                 |
| 增量   | `top_sql_delta_data`（及 `_awr`、`_hist`）                                    | 相邻采集点差分；AWR 补全分支写入 `_awr`                                        |
| 统计缓存 | `topsql_skew_data`, `topsql_esm_data`                                     | 各 metric 类型（CPU、Buffer、Disk、Elap、Execs 及 per-exec 变体）的偏度与 ESM 区间 |
| 结果   | `topsql_*_result` / `*_his`                                               | 当前与历史告警；`outlier_reason` 记录触发原因                                  |
| 挖掘设置 | `svmo_topsql_settings`, `esm_topsql_settings`, `esm_topsql_settings_hour` | SVM 与 ESM 算法参数（含 `SVMS_OUTLIER_RATE` 等）                          |
| 运维   | `opslog`, `message_log`                                                   | 步骤与错误日志                                                          |


**部署顺序**：`[ddl_table.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ddl_table.sql)` 末尾用 `@` 串联 Skew/ESM/Run 过程及 `[ORA_PRE_DEAL_SQLDATA.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_PRE_DEAL_SQLDATA.sql)`、`[ORA_AWR_CPU_DATA.sql](e:\win\AIGC\ORA_DETECT_PACKAGE\src\ORA_AWR_CPU_DATA.sql)`、`[ORA_CLEAN_DATA.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_CLEAN_DATA.sql)`。

**外部依赖**：

- **Enterprise Manager**：`SYSMAN.MGMT$METRIC_DETAILS` 等视图（同文件内示例），将监控数据落到分析库。
- **AWR**：`DBA_HIST_SQLSTAT`、`DBA_HIST_SNAPSHOT`、`DBA_HIST_SYS_TIME_MODEL`、`DBA_HIST_ACTIVE_SESS_HISTORY` 等。
- **Data Mining / Data Miner**：`DBMS_DATA_MINING`、`ODMR_UTIL`（Skew 过程）、可选 `DMUSER` schema 及 `asset_config`、`sql_ignore` 等配置表（在 Run 过程中引用，**本仓库 ddl 片段未完整展示时需单独建表**）。

---

## 3. 预处理：`[ORA_PRE_DEAL_SQLDATA](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_PRE_DEAL_SQLDATA.sql)`

- 按 `sql_id + plan_hash_value` 从 `top_sql_data` 用 **LAG** 计算 `cpus_delta`、`execs_delta`、`elap_s_delta`、`buffers_delta`、`disk_reads_delta`、`row_proc_delta`，并估算 `**inter_val`**（时间间隔归一化因子，用于与 20 分钟粒度相关逻辑）。
- 处理 **首点无 delta**、**execs=0 合并到上一行**、**全零行删除** 等边界。
- **冷启动补数**：若某 SQL 在 `top_sql_delta_data` 上时间跨度 **< 8 天** 且 `top_sql_awr_status` 非 YES，则从 AWR 拉历史写入 `top_sql_delta_data` 与 `top_sql_delta_data_awr`，随后对该 SQL 调用 **Buffer/Disk 的 per-metric** 及 CPU/Elap/Execs 的 Skew+ESM（**绝对量 Buffer/Disk 的 Skew 调用在源码中被注释**）。
- 结束时把新增 delta 行合并入 `**top_sql_delta_data_hist`**。

---

## 4. 检测子模块模式

### 4.1 Skew：`[ORA_TOPSQL_SKEW_CPU_MODEL.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_TOPSQL_SKEW_CPU_MODEL.sql)`（其它 `*_SKEW_`* 同构）

- 为每个 SQL 动态创建 **视图**（如 `TOP_SQL_DATA_SKEW_CPU_`*），指标多为 `**metric_delta / decode(execs_delta,0,1,execs_delta)`**（**每次执行平均**），与“总量”模型区分。
- `ODMR_UTIL.CREATE_SAMPLE_DATA` + `CREATE_EXPLORE_NODE_STATISTICS` 得到临时统计表，读取 `**CPUS_DELTA`** 行的 **AVG、STDDEV、SKEWNESS** 写入 `topsql_skew_data`，`sour` 区分 `'AWR'` / `'MEM'`（实时）。

### 4.2 ESM：`[ORA_TOPSQL_ESM_CPU_MODEL.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_TOPSQL_ESM_CPU_MODEL.sql)`

- 动态视图指向 `top_sql_delta_data` 或 `_awr`。
- `mining_function => 'TIME_SERIES'`，`settings_table_name => 'ESM_TOPSQL_SETTINGS'`（分钟粒度；失败时 **ORA-40206** 回退到 `ESM_TOPSQL_SETTINGS_HOUR`）。
- 从 `**DM$VP{model_name}`** 取最新点的 **lower/upper** 作为 `low_`/`high_` 写入 `topsql_esm_data`。

### 4.3 主检测：`[ORA_RUN_DETECT_CPU_MODEL.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_RUN_DETECT_CPU_MODEL.sql)`（其它 `ORA_RUN_DETECT_`* 同构）

- 从 `**asset_config`** 读取 `top_sql_alarm_rate` 作为 **SQL CPU 消耗占实例 DB_CPU 增量的比例阈值**（默认 0.1）。
- 对每个未在 `sql_ignore` 的 SQL：向 `**top_sql_data_temp`** 装入 **归一化 delta 序列**；读入历史 skew/esm；**重新计算** Skew（`MEM`）与 ESM（`MEM`）。
- **触发重训 SVM 的条件**：新偏度绝对值 **大于** 历史偏度，且分支 `**|skew| >= 0.5`** 与 `**< 0.5`** 两套逻辑（后续阈值略有差异）。
- SVM：**反复剔除 `PREDICTION=0` 中等于 min 的点** 再训练，避免最值锁死，直到离群点不是全局最小。
- **告警条件（CPU 示例）**：离群点时刻等于当前 `gath_time`*，且*  
`*(outlier > esm_high*10 OR |outlier-avg| >= 3*std)` **且** `cpus_delta/value_delta > ratio`*，则插入 `topsql_cpu_result` 与 `outlier_reason`、`topsql_cpu_result_his`。

Buffer/Disk/Elap/Execs 及 `***_PER`_*（per execution）** 文件遵循同一模式，仅指标列与类型名不同。

### 4.4 AWR 侧写：`[ORA_AWR_CPU_DATA.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_AWR_CPU_DATA.sql)`

- 用 **SQL 耗时增量占 DB CPU 增量** 的比例 `ration`（0.3–1）筛 SQL，写入 `topsql_cpu_result_his`（`type='T'`, `source='AWR'`），并展开 `DBA_HIST_ACTIVE_SESS_HISTORY` 事件到 `outlier_sql_event`。

### 4.5 网络：`[ORA_DETECT_NETWORK_MODEL.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_DETECT_NETWORK_MODEL.sql)`

- 使用 `network_metric_data` → 临时表 `netwrok_data_temp`（拼写保留），同样 **Skew + ESM + SVM**；与 Top SQL 共用 `svmo_topsql_settings`。

### 4.6 清理：`[ORA_CLEAN_DATA.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_CLEAN_DATA.sql)`

- 将 `top_sql_data` 增量并入 `top_sql_data_his`，删除 **10 天前** 的 `top_sql_data`、`topsql_skew_data`、`topsql_esm_data`、`top_sql_delta_data`。

---

## 5. 辅助与运维脚本

- `[skew_table.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\skew_table.sql)`：生成 **删除 ODMR$*** 临时表的 DROP 语句（Data Miner 垃圾清理）。
- `[ss.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ss.sql)`：spool 执行 `skew_table.sql` 到固定路径 `**/oracle/dm_script/result.sql`**（环境相关，换机需改）。
- `[ORA_RUN_DETECT_BUFFER_PER_MODEL_bak.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_RUN_DETECT_BUFFER_PER_MODEL_bak.sql)`：备份文件，通常不参与主流程。

---

## 6. 优势与风险（供后续迭代参考）

**优势**

- 全库内完成：无需外置 ML 服务；与 OEM/AWR 指标对齐。
- **Skew 变化** 作为是否刷新 SVM 的开关，减少无效训练。
- **ESM 置信带 + 3σ + 实例级占比** 多层过滤，降低纯模型噪声。

**风险与注意点**

1. **动态对象爆炸**：每 SQL 每指标动态 **VIEW/TABLE/MODEL** 名称，长期运行需配合 `skew_table.sql` 与模型清理，否则 **SYSAUX/用户表空间** 与数据字典对象数量压力大。
2. **SVM 可解释性**：One-Class + `PREDICTION=0` 的语义依赖 ODM 文档与数据分布，运维需文档化。
3. **潜在缺陷**：`[ORA_DETECT_NETWORK_MODEL](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_DETECT_NETWORK_MODEL.sql)` 中 `while` 循环里存在 `delete from top_sql_data_temp`，与当前使用的 `**netwrok_data_temp`** 不一致，疑似 **复制粘贴错误**，会导致网络分支逻辑异常（后续若改代码应重点核对）。
4. **SQL 注入风格**：大量字符串拼接 `dbid`、`inst_id`（多为数字）动态建视图；需保证调用源不可被篡改。
5. **配置表缺失**：`asset_config`、`sql_ignore`、`top_sql_data_temp` 等需在目标环境存在且与 `[ddl_table.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ddl_table.sql)` 中对象一致。
6. **脚本语法**：`[ddl_table.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ddl_table.sql)` 中个别语句 **末尾缺分号**（如 `opslog`、`topsql_cpu_result` 相关），直接全脚本执行可能报错，部署时需分段校验。

---

## 7. 与“后续工作”的衔接建议

后续若你要做 **重构、迁移到 PyOD/外部服务、或只保留规则引擎**，可优先固定三块边界：**增量表 schema**、**告警输出表**、**调度入口（谁依次调用 PRE_DEAL → RUN_DETECT → CLEAN）**。本分析已标出主文件与数据流，便于你指定下一项具体任务（例如：只改网络模块、或统一 per-exec 与总量模型、或补齐配置表 DDL）。

---

## 8. ML / AIOps 视角的优化建议与整改措施

以下从 **机器学习算法原理**、**业内 AIOps（Dynatrace/Datadog Watchdog/New Relic AI/阿里云 SLS 智能巡检/腾讯织云/OpsMind 等）落地经验**、以及**Oracle 内核侧工程实践**三方面，对当前实现给出可直接 backlog 化的改进清单。

### 8.1 算法选型的根本问题

**(A1) One-Class SVM 不适合当前场景。**

- 当前配置见 `[ddl_table.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ddl_table.sql)`：`SVMS_OUTLIER_RATE=0.0001` + `SVMS_KERNEL_FUNCTION=gaussian` + `SVMS_ACTIVE_LEARNING=ENABLE`。`0.0001` 的离群率几乎不会自然产出异常类，**真正的"异常"完全由代码里 `PREDICTION=0` 的硬切分 + 事后 ESM/3σ 规则决定**——这意味着 SVM 实质退化为"找最远点"，却带来了 One-Class SVM 对核函数、γ、样本尺度极其敏感的**全部缺点**。
- 业内 AIOps 对 **单指标、无标签、小样本** 的通用最佳实践排序：**Robust Z-Score / MAD ≳ Isolation Forest ≳ LOF ≫ One-Class SVM**。SVM 通常只用于高维、样本充足（> 10k）、有较好特征工程的场景。
- **整改**：
  - 短期：用 **MAD + Hampel filter** 替代"SVM + 事后 3σ"，逻辑等价但**参数可解释、训练零成本**（不用反复 `DBMS_DATA_MINING.CREATE_MODEL`）。
  - 中期：若要保留 ML，改用 **Isolation Forest**（ODM 的 `DBMS_DATA_MINING` 在 21c 起支持；或迁移外部 Python）。
  - 同时把 `outlier_reason` 中的**决策路径**保留下来，便于解释。

**(A2) ESM 配置缺季节性，且窗口太短。**

- 当前 `[ddl_table.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ddl_table.sql)` 设置：`EXSM_MODEL=EXSM_HOLT`（仅趋势）、`EXSM_PREDICTION_STEP=3`、`EXSM_INTERVAL_MIN`/`_HOUR`，`**exsm_seasonality` 被注释**。
- Oracle 数据库负载**几乎必然有 24h、168h 季节性**（白天/夜间、工作日/周末、月末跑批）。用 Holt 预测等价于"只看均值漂移"，会把**正常的晨间峰** 当成异常，把**周末本应下降**解读为性能劣化。
- 另一侧：`[ORA_CLEAN_DATA.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_CLEAN_DATA.sql)` 只保留 **10 天**，ESM 根本学不到 7 天季节周期（需要至少 2×seasonality 即 14 天）。
- **整改**：
  - `EXSM_MODEL` 改 `EXSM_HW`（Holt-Winters）或 `EXSM_HW_ADD`；`EXSM_SEASONALITY` 按粒度设置（20 分钟粒度对应 72、504）。
  - `top_sql_delta_data` 保留 **≥ 35 天**（5× 周季节）。
  - 对 **间歇性序列**（大量 0，例如低频 SQL）应在进 ESM 前先识别（零占比 > 70% 则不用 ESM），否则置信带会"被 0 拉宽"而失去敏感度。行业实践是改走 **Croston/SBA** 或纯规则。

**(A3) 用 skewness 做"漂移门控"不严谨。**

- `[ORA_RUN_DETECT_CPU_MODEL.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_RUN_DETECT_CPU_MODEL.sql)` 的核心门控是 `abs(round(skewness_,1)) > abs(round(skew_value_,1))`。
- 问题：偏度对**少量极值极其敏感**，且只反映 3 阶矩。真正的**分布漂移检测**应用 **KS 检验 / Wasserstein 距离 / PSI（Population Stability Index）**，业内稳定性监控几乎一致采用 PSI（金融风控 > 0.1 关注、> 0.25 触发重训的经验阈值广泛可迁移）。
- **整改**：用滚动窗口 PSI 替代 skewness 门控，阈值默认 0.1/0.25 分级。

### 8.2 特征工程层面的系统性缺陷

**(B1) 单变量 × 指标并行 → 告警风暴 + 遗漏关联异常。**

- 目前 **CPU / Buffer / Disk / Elap / Execs × (绝对量 vs per-exec) = 最多 10 条独立管线**，彼此无关联。
- 业内 AIOps 有一条共识：**SQL 性能异常本质是多维协同**（Elap↑ 常伴随 Buffer↑ 或 Disk↑，此时单列告警都是"症状"而非"根因"）。
- 一个慢 SQL 常在几分钟内触发 5–10 条告警 → **告警疲劳**，这是 AIOps 最常见的失败模式（Gartner 2022 报告显示 70% AIOps 项目因此被弃用）。
- **整改**：
  - 方案 A（轻量）：**规则聚合**。同 `(sql_id, plan_hash_value)` 的多指标命中，**N 分钟窗口内合并为一条**，附 `sub_factors` 列。
  - 方案 B（ML）：**多变量 Isolation Forest**。5 个 per-exec delta 作为特征向量一次建模，输出 `anomaly_score` 而非布尔；告警分级用分数分位数。
  - 方案 C（SOTA）：对 TopN SQL 用 **VAE / USAD / OmniAnomaly** 做多指标联合建模（适合走 Python 外置服务）。

**(B2) per-exec 和绝对量混用但不对等。**

- `[ORA_PRE_DEAL_SQLDATA](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_PRE_DEAL_SQLDATA.sql)` 内 **Buffer/Disk 的绝对量 Skew/ESM 调用被注释**，只保留 per-exec；而 **Execs** 本身只有绝对量。这样无法识别"**单次执行代价不变、但执行次数飙升**"这类经典异常（例如连接风暴、应用循环查询）。
- **整改**：明确**两类信号都要保留**：`per_exec_metric`（执行代价劣化）+ `exec_rate`（调用模式变化）；二者**组合告警**才能解释清楚（下表可作为根因分类指引）：
  - per_exec ↑, execs → ：执行计划劣化 / 数据量增长（查 `TOPSQL_PLAN_CHANGE`）。
  - per_exec → , execs ↑：应用行为变化 / 连接风暴（查会话并发）。
  - per_exec ↑, execs ↑：常见于发布事故（双重劣化，P1 告警）。
  - per_exec ↓, execs ↑：正常优化后放量，不告警。

**(B3) `inter_val` 把两种粒度混入同一序列。**

- `[ORA_PRE_DEAL_SQLDATA.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_PRE_DEAL_SQLDATA.sql)` 实时路径按 **20 分钟**规一化、AWR 冷启动路径按 **5 分钟** 规一化，**但都写进同一张 `top_sql_delta_data`**。ESM 假设等距采样，混入后置信带方差偏大。
- **整改**：AWR 序列 **只**进 `top_sql_delta_data_awr`，ESM/Skew 的 AWR 分支用独立模型与独立视图；两者在**告警层**合并即可。

### 8.3 数据质量 & 计数器语义

**(C1) 累计计数器的回绕处理不完整。**

- `top_sql_data` 来源的 `cpu_s / elap_s / buffers / disk_reads / execs` 都是**累计值**。触发重置的场景：
  - 数据库重启（从 0 开始）。
  - Shared Pool Flush / SQL aged-out → 同 `sql_id` 的新入驻 cursor 从 0 开始。
  - `plan_hash_value` 变化 → 新 partition 重新累计（源码 PARTITION BY 包含 PHV 已规避）。
- 源码用 `cpus_delta>=0 and execs_delta>=0 ...` 过滤负值，但**不区分"真零 delta"与"重置后首点"**。首点过滤掉后，**下一点的 delta** 实际上是"两个周期的累计"，形成一个巨大的人造尖峰 → 误报一次。
- **整改**：参考 Prometheus `rate()` 的处理：检测到 `当前值 < 上一值` 时，把当前值视为新基线的 0 点（`delta := current_value`），类似 **counter reset detection**。

**(C2) `execs_delta=0` 的合并改写了时间戳。**

- 源码把 `execs_delta=0` 而其它 delta 非零的样本并入**上一时间点的记录**，这打破了时间序列等间距假设，ESM 预测会在这些点产生 bias。
- **整改**：保留原始时间戳，但在 `top_sql_delta_data` 增列 `merged_from_ts`；ESM 视图在聚合前按 1 分钟桶**固定重采样**（`TRUNC(gath_time, 'MI')`）更稳妥。

**(C3) 10 天保留过短。**

- 除了季节性（上文），也影响**年级对比/同比**和**回测**。建议 `top_sql_delta_data` ≥ 35d，`top_sql_delta_data_hist` ≥ 180d，结果表与标签表 ≥ 365d（用 **分区表 + 压缩** 控制空间）。

### 8.4 模型生命周期管理（当前最大风险之一）

**(D1) 动态对象爆炸。**

- 每 `(sql_id, plan_hash_value) × 5 指标 × 2 算法（Skew/ESM）`，在一个 1000 SQL 的库里即 **≥ 10000 个动态对象**，且每次告警判定会 `DROP + CREATE` 一次 SVM 模型。副作用：
  - `DBA_MINING_MODELS` / `DBA_MINING_MODEL_SETTINGS` 数据字典暴增，AWR 快照与 `dbms_stats` 自身会变慢。
  - `DM$VP*`、`ODMR$*` 等 Data Miner 伴生对象若 `skew_table.sql` 没按期跑，SYSAUX 爆表。
  - `DBMS_DATA_MINING.CREATE_MODEL` 需要库级锁，**并发建模会互相阻塞**。
- **整改（强烈建议）**：
  - **SQL 分层**：按"DB Time 贡献占比"取 **TopN（例如 200）** SQL 独立建模；其余归入 **每 schema 一个全局模型** 或**规则分支**。TopN + 长尾规则的组合是业界通用方案（Dynatrace Davis / Datadog Watchdog 内部也按此分层）。
  - **模型 TTL**：`model_registry(model_name, last_trained, last_fired, sql_id, phv)`，N 天未命中则 drop。
  - **冷启动 30 天内禁止 SVM**，只走规则（MAD + ESM 置信带）。
  - 模型名加 **hash 后缀** 替代拼 `sql_id + phv` 以规避 128 字符上限（19c 开始 `sql_id` 13 位 + `plan_hash_value` 10 位 + prefix 本身已 27 位，极端情况会超长）。

**(D2) 并发与幂等。**

- `top_sql_data_temp` 是 `ON COMMIT PRESERVE ROWS` 全局临时表（session 级隔离 OK），但 **ODM 模型名全局唯一**：两个 job 并发为同一 SQL 建模会 `ORA-40286` 冲突。
- **整改**：模型名加 `USERENV('SID')` 或 `DBMS_UTILITY.GET_HASH_VALUE`；用 `DBMS_LOCK` 以 `(dbid, inst_id, sql_id, phv)` 为 key 串行化；或干脆把训练异步化（走 `DBMS_SCHEDULER` 队列）。

### 8.5 阈值工程（魔数大扫除）

散落在代码里的硬编码阈值：

- `esm_high_ * 10`（`[ORA_RUN_DETECT_CPU_MODEL.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_RUN_DETECT_CPU_MODEL.sql)`，告警触发）。
- `abs(skewness_) >= 0.5`（同上，SVM 门控）。
- `3*std_value`（同上，3σ 规则）。
- `ration > 0.3 and ration < 1`（`[ORA_AWR_CPU_DATA.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_AWR_CPU_DATA.sql)`）。
- `top_sql_alarm_rate` 默认 `0.1`（CPU 占比阈值，唯一外置的）。
- `v_interval_day < 8` 冷启动判定（`[ORA_PRE_DEAL_SQLDATA.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_PRE_DEAL_SQLDATA.sql)`）。
- `rownum < 50` / `rownum < 2000` 等样本截断散落在多处。

**整改**：

- 建一张 `detect_threshold(metric_type, env, time_window, param_name, param_value)`，**所有魔数外置**，支持按实例/时段覆盖（月末/发布窗口加宽阈值）。
- `3σ` 换 `**k × MAD`**（k=3.5 约等同 3σ 但对重尾稳健），因为 Oracle SQL 性能分布几乎全是**对数正态/重尾**分布，均值-方差统计在这里是**统计学上错误**的选择。
- `esm_high * 10` 这种**乘法放大式阈值**没有普适性，建议改为 `outlier > ESM_upper + k × residual_MAD`（残差 MAD），可跨指标统一。

### 8.6 评估与反馈闭环（当前完全缺失）

- 没有任何**标签**回流：DBA 手工判"误报/真异常"的结果没地方存。
- 没有**回测**：新阈值上线前不会在历史数据上跑一遍看 PR 曲线。
- **整改**：
  - 在结果表加 `ack_status varchar2(16)`（`NEW/ACK/FALSE_POSITIVE/RESOLVED`）、`ack_by`、`ack_time`、`root_cause_tag`。
  - 每月 ETL 算 **Precision / Recall / F1 / MTTA / MTTR**；关键看 **误报率下降趋势**（AIOps 项目头号 KPI）。
  - 搭一个 **replay 工具**：从 `top_sql_delta_data_hist` 回放到新参数，输出 PR 曲线；新阈值/新模型上线前强制回测。

### 8.7 告警工程（AIOps 生产落地必备）

**(G1) 告警聚合与抑制。**

- 目前一次性能事故 → 5–10 条告警分散在 `topsql_*_result`。
- **整改**：新增 `alert_event` 主表（事件维度，而非指标维度）；对 `(dbid, inst_id, sql_id, phv)` 在 N 分钟滑窗内的多指标命中 **合并为一个 event**，`sub_signals` 列存 JSON 子因子。

**(G2) 实例级 / 集群级关联。**

- 同一实例多 SQL 同时异常 → 很可能是**实例级负载**（CPU runqueue 高、IO 抖动），应**升级为实例事件**并**抑制 SQL 级告警**。
- RAC / DG 场景：主节点告警在备节点的复制延迟也会触发，需拓扑抑制。

**(G3) 根因提示。**

- 当前 `outlier_reason` 只存统计量。DBA 收到告警时需要的**可行动信息**：
  - 执行计划变化（`TOPSQL_PLAN_CHANGE` 已有数据，未关联到 result）。
  - Top 3 等待事件（`outlier_sql_event` 已有，未关联）。
  - 绑定变量嗅探 / 统计信息过期。
  - IO 热点对象、锁/闩资源。
- **整改**：在产生告警时，**同步写一张 `alert_context` 表**，把上述线索 JOIN 进去（这些数据都已在库内）；这一步是"**从异常检测走向根因定位**"最高 ROI 的工作。

**(G4) 分级与置信度。**

- 当前告警只有"有/无"。补齐 `severity (P1-P4)` 与 `confidence`（SVM probability + 规则命中数量 → 加权）。

### 8.8 概念漂移与变更事件

- Oracle 库的**正常基线**会因：发布变更、数据量增长、统计信息重收集、业务高峰切换而自然漂移。当前无漂移检测，长期会出现**漂移后告警全失效**或**全变噪声**两种极端。
- **整改**：
  - 周期性 PSI（见 A3）触发**强制重训**。
  - 接入 **CMDB 变更单 / 发布系统**：变更窗口内**抑制告警**、变更后 N 小时内**放宽阈值**并重训 baseline。这是 Datadog / New Relic 的标准做法。

### 8.9 工程稳健性杂项

- `**WHEN OTHERS THEN NULL`** 大量出现（`[ORA_TOPSQL_SKEW_CPU_MODEL.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_TOPSQL_SKEW_CPU_MODEL.sql)` 等）。至少应 `RAISE` 严重错误（`ORA-00600/04031/01555` 等），其余 `log + continue`。
- `**drop constraint` 立即在 `add constraint` 之后**（`[ddl_table.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ddl_table.sql)` 的 `topsql_buffer_result` / `topsql_disk_result` / `topsql_cpu_result` / `TOPSQL_ELAP_RESULT`），改主键为索引。这意味着 **同 key 可多行** —— 可能是为"历史追溯" 用，但当前没有序号列，等于**可覆盖/丢失**。建议加 `alert_seq`/`alert_id` 列做真正的唯一键。
- `**netwrok_data_temp` 拼写**（Network → netwrok）与 `[ORA_DETECT_NETWORK_MODEL.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_DETECT_NETWORK_MODEL.sql)` 内 `delete from top_sql_data_temp` 的**表名错误**已在第 6 节标记，属 P0 bug。
- `[ss.sql]`/`[ss.sh]` 使用硬编码 `/oracle/dm_script/` 路径，迁移环境需清理。

### 8.10 目标架构（演进蓝图）

```mermaid
flowchart TB
  subgraph collect [采集层]
    OEM[OEM Metrics]
    AWR[AWR / ASH]
    CMDB[CMDB / 发布事件]
  end
  subgraph gold [Gold 特征层]
    GOLD["top_sql_metrics_gold\nper-exec + rate + 等距重采样"]
    CTX["context: plan_change,\nwait_event, exec_events"]
  end
  subgraph rules [规则层 / 覆盖长尾]
    R1["MAD / Hampel"]
    R2["Holt-Winters + 季节"]
    R3["CUSUM 变更点"]
  end
  subgraph ml [ML 层 / TopN 精细]
    ML1["全局多变量 IForest\n(TopN SQL)"]
    ML2["PHV family 共享 baseline"]
  end
  subgraph aggr [聚合 & 根因]
    AG["告警聚合\n(SQL / 实例 / 拓扑)"]
    RC["根因提示:\nplan change / wait / IO"]
    SEV["分级 + 置信度"]
  end
  subgraph loop [反馈闭环]
    ACK["DBA ack / 标签"]
    EVAL["Precision/Recall\nMTTA/MTTR 面板"]
    DRIFT["PSI 漂移检测"]
  end
  OEM --> GOLD
  AWR --> GOLD
  AWR --> CTX
  CMDB --> AG
  GOLD --> R1
  GOLD --> R2
  GOLD --> R3
  GOLD --> ML1
  GOLD --> ML2
  R1 --> AG
  R2 --> AG
  R3 --> AG
  ML1 --> AG
  ML2 --> AG
  CTX --> RC
  AG --> RC
  RC --> SEV
  SEV --> ACK
  ACK --> EVAL
  EVAL --> DRIFT
  DRIFT --> ML1
  DRIFT --> ML2
```



### 8.11 整改优先级清单（落地 backlog）

**P0 —— 必改（bug / 稳定性，< 1 周）**

- [bug] `[ORA_DETECT_NETWORK_MODEL.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ORA_DETECT_NETWORK_MODEL.sql)` while 循环内 `delete from top_sql_data_temp` → `netwrok_data_temp`。
- [bug] `[ddl_table.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\ddl_table.sql)` 缺分号、`drop constraint` 悬空、`@` 脚本引用顺序校验。
- [稳定] 动态模型/视图 TTL 清理 Job（配合 `[skew_table.sql](e:\edwin\AIGC\ORA_DETECT_PACKAGE\src\skew_table.sql)`）；`WHEN OTHERS THEN NULL` 按错误码分类。
- [稳定] ODM 模型名加 hash 后缀 & 并发锁，避免 128 字符与训练冲突。

**P1 —— 高 ROI Quick Win（2–4 周）**

- 阈值全部外置到 `detect_threshold` 配置表（含指标 × 环境 × 时段）。
- 告警聚合：同 SQL N 分钟合并；补 `severity` + `confidence`。
- `outlier_reason` 扩展关联 `TOPSQL_PLAN_CHANGE` + `outlier_sql_event` → **根因提示表**。
- `3σ → MAD`；ESM 启用季节项（或改 Holt-Winters）；保留期 ≥ 35 天。
- 冷启动 30 天内只走规则，不建 SVM。
- AWR 与实时路径**模型隔离**（不同视图、不同模型名）。

**P2 —— 架构级（1–3 个月）**

- SQL 分层：TopN 多变量 IForest + 长尾 PHV family 共享 baseline。
- 反馈闭环：`ack_status` + 月度 PR / MTTA 面板 + 历史 replay 工具。
- PSI 漂移检测 + CMDB 变更联动（窗口抑制 / 变更后重训）。
- per-exec × exec-rate 组合根因分类（8.2-B2 四象限）。

**P3 —— 长期（3 个月+）**

- 迁移 ML 层到外部 Python（PyOD / Prophet / Darts / Merlion），Oracle 只做数据与上下文；ODM 保留做快速在线 MAD/ESM。
- 引入 LLM 做告警摘要与根因自然语言解释（将 `alert_context` 作为 prompt 上下文）。
- 实例级 / 集群级关联的拓扑抑制规则引擎。

