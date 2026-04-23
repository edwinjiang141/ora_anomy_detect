---
name: Oracle SQL 异常检测算法选型与重构方案
overview: 基于 Oracle 19c 仅有 One-Class SVM、23ai 新增 MSET-SPRT 的算法约束，分析当前 "ESM + Skewness + OC-SVM" 组合从原理到工程实现的系统性问题，并给出两段式重构路径：19c 阶段以 ESM-HW + MAD + PSI 组合替代 OC-SVM，升级 23ai 后以 MSET-SPRT 为主检测器、ESM 降格为可视化、Skewness 彻底删除。
todos: []
isProject: false
---

# Oracle SQL 异常检测算法选型与重构方案

> 本文档是对 [.cursor/plans/src_oracle_sql_异常检测分析_c91f7824.plan.md](.cursor/plans/src_oracle_sql_异常检测分析_c91f7824.plan.md) 第 8 节"ML / AIOps 视角的优化建议"的**算法视角深化与重构方案定稿**。
>
> 前提约束：**只用 Oracle 数据库自带的异常检测算法**。目前 Oracle 官方提供的有 **One-Class SVM（19c+）** 和 **MSET-SPRT（23ai+）**。若二者都不合适，允许改用 Oracle 其它内置算法（EM、K-Means、ESM 等）。

---

## 0. 核心结论（先说结论）

1. **当前 `ESM + Skewness + One-Class SVM` 的组合从算法原理上就不合理**：
  - **Skewness 做"漂移门控"是错的**：3 阶矩只反映长尾方向变化、自引用污染、阈值 0.5 在重尾分布上几乎永远触发、`round(_, 1)` 量化噪声直接决定门控；
  - **OC-SVM 在单变量 + 小样本 + `SVMS_OUTLIER_RATE=0.0001`** 下实质等价于 `SELECT MAX(delta_data)`，ML 部分无任何信息增益；while-loop 反复剔最小值并重训更是反模式；
  - **ESM 不是算法错，是参数错**：用 `EXSM_HOLT` 没开季节 + 10 天保留 < 2× 季节周期 + AWR/实时粒度混入同一张表，破坏了等距采样假设。
2. **停留在 Oracle 19c 的可行最优方案**（**方案 A**）：**放弃 OC-SVM 作主检测器**，改为 **ESM-HW（开启季节）置信带 + 库内 MAD/Hampel + 滑窗 PSI 漂移门控**；Skewness 彻底删除；OC-SVM 仅在多变量 + `PREDICTION_PROBABILITY` 的正确用法下作补充，且仅用于 TopN SQL。
3. **升级到 21c/23ai 的目标方案**（**方案 MSET**）：**MSET-SPRT 单算法替代整个 SVM + 多指标独立并行栈**；ESM-HW 降格为"人类可解释的置信带"辅助展示；Skewness 删除。这是 Oracle 自己在 Exadata Cloud Service / Autonomous Database 异常预测里用的算法，**天生为多变量系统性能监控设计**。
4. **是否需要 `MSET + ESM + Skewness`？** —— **不需要**。MSET 已完全覆盖 ESM 的检测职能且是多变量的；SPRT 序列假设检验已包含变化点感知，无需 Skewness。ESM 仅保留展示用。
5. **落地策略**：两段式推进。Phase 1-2 在 19c 完成 ESM-HW + MAD + 告警聚合 + 根因关联（可解决当前 80% 的痛点）；Phase 3 升级 23ai 后切 MSET，ESM/MAD 保留为可视化与长尾兜底。

---

## 1. 当前 `ESM + Skewness + OC-SVM` 组合不合理的根因

### 1.1 Skewness 作为"是否重训 SVM"的门控 —— 统计学与工程学双错

当前门控逻辑：

```89:89:src/ORA_RUN_DETECT_ELAP_MODEL.sql
if abs(round(skewness_,1)) > abs(round(skew_value_,1))  and abs(skewness_)>=0.5 then
```

四个致命问题：

- **自引用污染**：`skew_value_` 本身也是在含异常点的窗口上算出来的；新窗口里一旦来一个尖峰，skewness 立刻跳（3 阶矩对极端值的敏感度是 4 次方级），触发重训 —— **要检测的异常点自己就是重训触发器**，相当于"用离群点重训模型再去识别离群点"，baseline 会被反复往异常方向拉。
- **只反映 3 阶矩，与"分布漂移"不等价**：真正的分布漂移检测业内几乎统一用 **PSI（Population Stability Index）/ KS 检验 / Wasserstein 距离**。Skewness 对"对称但方差大幅变化"或"同向同比例漂移"**完全失明**。
- **阈值 0.5 没有普适性**：Oracle SQL 性能指标分布通常是**对数正态 / 重尾**（执行时间从几十毫秒到几十秒跨 3-4 个数量级），**baseline skewness 就经常 > 2**，`0.5` 门限在 99% 的 SQL 上永远触发，等同于**每次都重训**。
- `**round(_, 1)` 四舍五入后比较**：0.56 vs 0.61 都是 0.6，相等不触发；但 0.64 vs 0.65 前者 0.6、后者 0.7，触发 —— **一位小数的量化噪声直接决定门控**，完全不可重复。

**结论**：**Skewness 门控必须删除**，用 **滑窗 PSI（阈值 0.1 关注 / 0.25 重训）** 或**时序变化点检测（CUSUM / BOCPD）** 替代。

### 1.2 OC-SVM 在本场景下退化为"排序取最大值"

当前实现：

```94:124:src/ORA_RUN_DETECT_ELAP_MODEL.sql
DBMS_DATA_MINING.DROP_MODEL(model_name_);
...
DBMS_DATA_MINING.CREATE_MODEL(
  model_name          => model_name_,
  mining_function     => dbms_data_mining.classification,
  data_table_name     => 'top_sql_data_temp',
  case_id_column_name => 'GATH_TIME',
  target_column_name  => NULL,
  settings_table_name => 'svmo_topsql_settings');

v_sql:= 'select delta_data,gath_time from (... where PREDICTION('||model_name_||' USING *)= 0 order by delta_data desc) where rownum=1)';
EXECUTE IMMEDIATE v_sql into outlier_elap,delta_time_;
select min(delta_data) into min_elap from top_sql_data_temp;

while (outlier_elap=min_elap) loop
    delete from top_sql_data_temp where delta_data=min_elap;
    DBMS_DATA_MINING.DROP_MODEL(model_name_);
    DBMS_DATA_MINING.CREATE_MODEL(...);
    ...
end loop;
```

训练参数：

```106:111:src/ddl_table.sql
  INSERT INTO svmo_topsql_settings (setting_name, setting_value) VALUES
  (dbms_data_mining.SVMS_OUTLIER_RATE,'0.0001');
  INSERT INTO svmo_topsql_settings (setting_name, setting_value) VALUES
  (dbms_data_mining.SVMS_KERNEL_CACHE_SIZE,'50000000');
  INSERT INTO svmo_topsql_settings (setting_name, setting_value) VALUES
  (dbms_data_mining.svms_kernel_function, dbms_data_mining.svms_gaussian);
```

四个根本性问题：

1. `**SVMS_OUTLIER_RATE=0.0001**`：单个 SQL 的样本量通常 100–2000。`0.0001 × 2000 = 0.2`，即 **OC-SVM 期望训练集里几乎没有异常**，边界会被调到"所有样本都在内"，然后 `PREDICTION=0` 那一个点必然是边缘最远点。再配合 `order by delta_data desc ... rownum=1`，整段 ML 逻辑**严格等价于** `SELECT MAX(delta_data) FROM top_sql_data_temp`，**不需要任何模型**。
2. **while 循环反复剔 min 值再重训**：OC-SVM 根本不是设计成这么用的。每次 `CREATE_MODEL` 需要库级锁 + 写数据字典，循环 N 次 = **N 次 DDL**，成本是常规查询的千万倍，且模型参数完全不稳定（Gaussian 核的 γ 默认按样本方差估计，每轮都变）。这段逻辑**本质是在做"剔 min 后的 max"**，用一行 `SELECT NTH_VALUE(...)` 或简单 SQL 就能实现。
3. **单变量 OC-SVM 是反模式**：OC-SVM 原本是为高维空间设计的（`d ≥ 10`、`n > 10000`）。在 d=1 上用 Gaussian 核 OC-SVM，**理论上和带宽合适的 Parzen 窗核密度估计等价**，而后者在 1 维下又可以用 **MAD（中位数绝对偏差）+ 分位数**做到相同精度、零训练成本、参数全透明。
4. `**PREDICTION_PROBABILITY` 完全未使用**：OC-SVM 其实会输出概率（距离边界的距离经 Platt scaling），代码里只用了布尔 `=0`，直接丢弃了 ML 唯一的信息增量。

**结论**：**19c 下 OC-SVM 作为单变量检测器应该彻底换掉**。保留 ODM 的唯一合理用法是**多变量联合**（把 CPU/Buffer/Disk/Elap/Execs 5 维一起喂），且必须用 `PREDICTION_PROBABILITY` 而非布尔。

### 1.3 ESM 算法没选错，是**参数与数据管道**错了

```206:235:src/ddl_table.sql
CREATE TABLE esm_topsql_settings(...);
begin
  insert into esm_topsql_settings values(dbms_data_mining.algo_name, dbms_data_mining.algo_exponential_smoothing);
  insert into esm_topsql_settings values(dbms_data_mining.exsm_interval, dbms_data_mining.EXSM_INTERVAL_MIN);
  insert into esm_topsql_settings values(dbms_data_mining.EXSM_OPT_CRITERION, dbms_data_mining.EXSM_OPT_CRIT_MAE);
  INSERT INTO esm_topsql_settings VALUES(dbms_data_mining.exsm_prediction_step, '3');
  INSERT INTO esm_topsql_settings VALUES(dbms_data_mining.exsm_model, dbms_data_mining.EXSM_HOLT);
  --insert into esm_aws_settings values(dbms_data_mining.exsm_seasonality, '2');
end;
```

- `**EXSM_HOLT`（无季节）+ 季节项被注释**：Oracle 业务库几乎必然有 24h / 168h 季节性（晨峰、周末、月末批处理）。用 Holt 预测等价于"只看均值 + 趋势漂移"，**把正常晨峰当异常、把周末下降解读为性能劣化**。
- **数据保留仅 10 天**（见 [src/ORA_CLEAN_DATA.sql](src/ORA_CLEAN_DATA.sql)）：Holt-Winters 学 7 天季节周期至少需要 14 天；要区分"真漂移 vs 当周波动"至少 28 天。
- **AWR（5 分钟粒度）与实时（20 分钟粒度）混入同一张 `top_sql_delta_data`**（见 [src/ORA_PRE_DEAL_SQLDATA.sql](src/ORA_PRE_DEAL_SQLDATA.sql)），ESM 假设等距采样 —— **混入后置信带方差估计必然偏大、灵敏度下降**。
- `**esm_high_ * 10` 放大阈值**（见 [src/ORA_RUN_DETECT_ELAP_MODEL.sql](src/ORA_RUN_DETECT_ELAP_MODEL.sql) 第 142 行）没有统计含义，不同指标幅度差异大时**在某些指标上永远不会触发，在另一些指标上频繁触发**。

**结论**：**ESM 保留，但必须改 Holt-Winters + 季节项 + AWR/实时模型隔离 + 保留 ≥ 35 天 + 阈值改残差 MAD**。

### 1.4 三者耦合的系统性后果

```mermaid
flowchart LR
  skewBroken["Skewness 门控\n3 阶矩 + 自引用"] --> retrainNoise["重训噪声驱动"]
  svmDegraded["OC-SVM 0.0001 率\n+ while 剔 min"] --> maxOp["等价 MAX()"]
  esmMiscfg["ESM Holt 无季节\n10 天保留"] --> falseBand["置信带失真"]
  retrainNoise --> fp["误报"]
  maxOp --> fp
  falseBand --> fp
  maxOp --> fn["漏报（次高点被忽略）"]
  falseBand --> fn
  retrainNoise --> cost["模型对象爆炸\nSYSAUX 压力"]
```



---

## 2. Oracle 19c 限制下的可行改造方案（只有 One-Class SVM 可用）

### 2.1 Oracle 19c ODM 异常检测 / 聚类算法矩阵（事实澄清）

- **Anomaly Detection（19c 唯一官方）**：`ALGO_SUPPORT_VECTOR_MACHINES` + `target_column_name = NULL`（即 One-Class SVM）。
- **可"借位"的相关算法**：
  - `ALGO_EXPECTATION_MAXIMIZATION`（EM 聚类）支持 `CLUSTER_PROBABILITY`，可以用"最小簇概率"做异常打分（业内 fallback 方案）。
  - `ALGO_KMEANS` 支持 `CLUSTER_DISTANCE`，用"到最近簇中心的距离"做异常打分。
  - `ALGO_EXPONENTIAL_SMOOTHING`（ESM）本身不是异常检测，但预测置信带 `upper/lower` 可直接作为阈值。
- **纯 SQL 可实现、无需 ODM**（在 19c 下性价比最高）：MAD / Hampel / EWMA / PSI / CUSUM，一条 `STATS_MEDIAN + PERCENTILE_DISC` 或解析函数即可。

### 2.2 19c 下三个候选方案

#### 方案 A（强烈推荐）：ESM-HW 置信带 + MAD/Hampel 规则 + 删除 OC-SVM

- **主检测器**：**MAD（中位数绝对偏差）**，判定 `|x - median| > 3.5 × 1.4826 × MAD`（k=3.5 约等于 3σ 但对重尾稳健，1.4826 为正态分布下 MAD 与 σ 的换算系数）。
- **时序基线**：**ESM-HW（Holt-Winters）+ 季节项**，产生 `upper/lower`，用作"动态阈值"。
- **触发条件**：`x > ESM_upper + k × residual_MAD` **且** `SQL DB_Time 占比 > ratio_`（保留当前 `asset_config.top_sql_alarm_rate`）。
- **漂移门控**：**滑窗 PSI（14d vs 28d）**，PSI > 0.25 才强制更新基线；Skewness 删除。
- **完全不用 ODM 异常检测模型**，只用 ODM 的 ESM 做时序预测。
- **优点**：训练零成本、参数全透明、对小样本友好、对重尾分布正确。
- **缺点**：仍是**单变量**思路，需要配合 2.4 的四象限规则在规则层做多指标聚合。

#### 方案 B（可选补充）：正确使用 OC-SVM —— 多变量 + 概率输出

- 把 `top_sql_data_temp` 的 `delta_data` 从单列扩展为 **5 列**（per-exec CPU/Buffer/Disk/Elap + exec_rate），让 OC-SVM 真的做多维异常检测。
- `SVMS_OUTLIER_RATE` 改到 **0.02–0.05**（业内典型，对应期望 2–5% 异常）。
- 用 `PREDICTION_PROBABILITY(... USING *)` 作为分数而非布尔；分数分位数决定告警分级。
- **删除 while-loop**（该逻辑本质错误）。
- 训练数据要求 **≥ 500 样本**；< 500 回退到方案 A 的 MAD 规则。
- **优点**：保留 ODM 栈，符合"用 Oracle 自带算法"的硬约束。
- **缺点**：OC-SVM 对核带宽敏感，d=5 时依旧不如 Isolation Forest/MSET 稳健；**仅作 A 的补充**。

#### 方案 C（备选，不推荐为主）：用 EM 聚类代替 OC-SVM

- `ALGO_EXPECTATION_MAXIMIZATION` 建 5 维混合高斯模型，取 `CLUSTER_PROBABILITY` 最小簇下的样本作异常。
- 19c 下比 OC-SVM 稍好（因为 EM 原生支持概率、不需要离群率参数），但仍不如 MSET。
- 适合**作为过渡期"继续用 ODM 模型"的折中**，如果管理层要求"必须有 ODM 模型在运行"。

### 2.3 19c 方案对比矩阵

- **方案 A（ESM-HW + MAD + PSI）**：实施成本低（2–4 周），误报率下降最明显，唯一短板是依赖代码层做多指标聚合。**首选。**
- **方案 B（多变量 OC-SVM，正确用法）**：中等成本（1–2 月），作为 A 的补充用在 TopN SQL 上。
- **方案 C（EM 聚类异常打分）**：和 B 差不多成本，稍低效果；仅在"必须用 ODM 模型"的硬要求下选。

### 2.4 19c 特征工程与告警聚合（不依赖算法升级即可落地）

- **per-exec × exec_rate 四象限根因规则**（纯规则，立刻可做）：
  - per-exec ↑、execs → ：执行计划劣化 / 数据量增长 → 关联 `TOPSQL_PLAN_CHANGE`
  - per-exec → 、execs ↑：应用连接风暴 / 循环调用 → 关联 ASH 并发
  - per-exec ↑、execs ↑：P1 事故（双重劣化）
  - per-exec ↓、execs ↑：正常优化后放量，**抑制告警**
- **告警聚合**：同 `(sql_id, plan_hash_value)` 在 N 分钟窗口内的多指标命中合并为一条 `alert_event`，`sub_signals` 列用 JSON 存子因子。

---

## 3. Oracle 21c / 23ai 升级路径：MSET-SPRT 方案

### 3.1 MSET-SPRT 简介 & 为什么它几乎是"为 SQL 性能异常检测量身定做"

- **MSET**（Multivariate State Estimation Technique）起源于核电站设备异常检测，Oracle 从 **23ai** 起以 `ALGO_MSET_SPRT` 集成进 `DBMS_DATA_MINING`（OML4SQL）。
- 机制：
  1. **训练阶段**：从"正常状态"历史样本里建一套"记忆矩阵"（D），学到变量间的相关结构；
  2. **推理阶段**：给定当前观测 `x_t`，MSET 估出"如果系统在正常态，各变量应有的值 `x̂_t`"；
  3. **残差 `r_t = x_t - x̂_t`** 送入 **SPRT（Sequential Probability Ratio Test）** 做序列假设检验，输出概率 + 告警标签。
- **对本场景的天然契合**：
  - **多变量原生支持** → 直接解决"多指标独立告警风暴"（本项目最严重的业务痛点之一）。
  - **学变量间结构化相关** → `Elap ≈ CPU_time + IO_wait + Concurrency_wait` 的物理关系会被隐式学到；某一指标单独飙升而其它不动时，残差立刻放大，漏报率远低于独立单指标。
  - **SPRT 原生做变化点检测** → **彻底替代 Skewness 门控**，且有明确统计置信度（`p-value`）可以映射到 `confidence` 列。
  - **对重尾分布鲁棒**（残差层面做假设检验，不直接假设正态）。
  - **Oracle 自己在 Exadata Cloud Service / Autonomous Database 上就用 MSET2 做硬件 / 性能异常预测** —— 权威背书。

### 3.2 MSET-only 还是 `MSET + ESM + Skewness`？

**结论：`MSET-SPRT` 作主检测器 + `ESM-HW` 保留作"告警展示用置信带" + Skewness 彻底删除。** 理由：

- **MSET 已经包含了 ESM 的全部检测职能**（MSET 的状态估计本身就是基于历史的"正常态预测"，和 ESM 同父异母），且是多变量的，**不需要 ESM 参与检测**。
- **但 ESM 的 `upper/lower` 置信带是给 DBA 看的"人类可读阈值"**，在告警卡片 / Grafana 面板里非常有用 —— **保留 ESM 只用于 UI 展示，不参与告警触发**。
- **Skewness 在 MSET 架构下完全失去意义**：MSET-SPRT 已经把"是否需要告警"用统计假设检验解决了，也已经内置漂移感知（SPRT 的序列性），**必须删除**，避免又引入错误的门控。

### 3.3 目标架构（MSET 为主）

```mermaid
flowchart TB
  subgraph collect [采集层]
    OEM[OEM Metrics]
    AWR[AWR / ASH]
    CMDB[CMDB / 发布事件]
  end
  subgraph gold [Gold 特征层]
    GOLD["top_sql_metrics_gold\n1min 等距 + per-exec + exec_rate"]
    CTX["plan_change / wait_event /\nexec_events 上下文"]
  end
  subgraph mset [MSET-SPRT 检测层]
    TopN["TopN SQL\n每 SQL 一个 MSET 模型"]
    PhvFam["长尾: PHV family\n共享 baseline"]
    Cold["冷启动 <30d:\nMAD 规则兜底"]
  end
  subgraph viz [可解释层]
    ESMband["ESM-HW 置信带\n仅作可视化"]
    MADrule["per-exec × exec_rate\n四象限根因"]
  end
  subgraph aggr [告警聚合]
    AG["按 (sql_id, phv)\nN 分钟合并为 event"]
    RC["根因提示:\nplan_change / wait / IO"]
    SEV["severity + confidence\n(SPRT p-value)"]
  end
  subgraph loop [反馈闭环]
    ACK["DBA ack / 标签"]
    EVAL["月度 PR/MTTA/MTTR"]
    DRIFT["PSI + CMDB 变更联动"]
  end
  OEM --> GOLD
  AWR --> GOLD
  AWR --> CTX
  CMDB --> AG
  GOLD --> TopN
  GOLD --> PhvFam
  GOLD --> Cold
  GOLD --> ESMband
  GOLD --> MADrule
  TopN --> AG
  PhvFam --> AG
  Cold --> AG
  ESMband --> SEV
  MADrule --> RC
  CTX --> RC
  AG --> RC
  RC --> SEV
  SEV --> ACK
  ACK --> EVAL
  EVAL --> DRIFT
  DRIFT --> TopN
  DRIFT --> PhvFam
```



### 3.4 MSET 工程化要点

- **SQL 分层**（必须）：按"DB Time 贡献占比"取 TopN（例 200）独立建 MSET；中尾按 `plan_hash_value` family 共享一个 baseline；长尾走 MAD 规则。**不要每 SQL 一模型** —— 数据字典对象爆炸问题在 23ai 依旧存在。
- **特征向量（6 维）**：`per_exec_cpu, per_exec_buffer, per_exec_disk, per_exec_elap, exec_rate, wait_ratio`（wait_class 聚合比例，可选）。
- **模型 TTL**：`model_registry(model_name, last_trained, last_fired, sql_id, phv)`，N 天未命中则 drop。
- **并发安全**：模型名加 `DBMS_UTILITY.GET_HASH_VALUE` 后缀 + `DBMS_LOCK` 串行化，避免 `ORA-40286` 与 128 字符上限。
- **MSET 训练窗口**：**≥ 35 天**（覆盖周季节 × 5 次重复），数据保留期同步扩大。
- **SPRT 参数**：`alpha=0.01`（容许误报率）、`beta=0.05`（容许漏报率） —— 业内典型值，可外置到 `detect_threshold`。

---

## 4. 两段式落地路线图

### Phase 1（19c，2–4 周，P0 / P1）

- 删除 Skewness 门控（`[src/ORA_RUN_DETECT_*_MODEL.sql](src/ORA_RUN_DETECT_ELAP_MODEL.sql)` 所有 `abs(round(skewness_,1)) > ...` 分支链）。
- 删除 OC-SVM 的 while-loop 剔 min 重训逻辑（改为 `NTH_VALUE` 或直接 MAD）。
- ESM 切 `EXSM_HW` / `EXSM_HW_ADD` + 开启季节项（20 分钟粒度 72 / 小时粒度 168）。
- `top_sql_delta_data` 保留期扩至 **≥ 35 天**。
- AWR 路径与实时路径**模型隔离**（不同视图、不同模型名，不再混入同一张表）。
- 阈值全部外置到 `detect_threshold` 配置表，`3σ → 3.5 × MAD`。
- 冷启动 30 天内只走规则（不建 ODM 模型）。
- 修第 8 节列出的 P0 bug（`netwrok_data_temp` 表名错、`ddl_table.sql` 缺分号、`drop constraint` 悬空）。

### Phase 2（19c，1–2 月，P2）

- per-exec × exec_rate 四象限规则引擎。
- 告警聚合 `alert_event` 主表 + `sub_signals` JSON。
- 根因关联 `TOPSQL_PLAN_CHANGE` + `outlier_sql_event` → `alert_context`。
- 反馈闭环表 `ack_status`、`ack_by`、`ack_time`、`root_cause_tag`；月度 PR / MTTA / MTTR 面板。
- 历史 replay 工具（从 `top_sql_delta_data_hist` 回放到新参数，输出 PR 曲线）。

### Phase 3（升级 23ai，2–3 月，P3）

- 以 **方案 A（ESM-HW + MAD + 四象限规则）与 MSET-SPRT 并行 A/B 运行**至少 4 周；用 Phase 2 搭好的 PR 曲线评估切换。
- 逐步把 TopN SQL 迁到 MSET，中尾走 PHV family 共享 MSET，长尾保留 MAD。
- ESM 降格为展示层（告警卡片置信带）。

### Phase 4（长期）

- PSI 漂移检测 + CMDB 变更窗口抑制。
- 实例 / 集群级关联抑制规则引擎（同实例多 SQL 同时异常 → 升级为实例事件并抑制 SQL 级告警）。
- 可选：LLM 生成告警摘要与根因自然语言解释（prompt = `alert_context`）。

---

## 5. 代码改动映射到文件级


| 文件                                                                                                        | Phase 1（19c）                                                                                                                                                           | Phase 3（23ai）                                                             |
| --------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| [src/ddl_table.sql](src/ddl_table.sql)                                                                    | `esm_topsql_settings`：`EXSM_HOLT` → `EXSM_HW`/`EXSM_HW_ADD`，解注释 `exsm_seasonality`；新增 `detect_threshold`、`alert_event`、`alert_context`、`model_registry`、`ack_status` 表 | `svmo_topsql_settings` 替换为 `algo_mset_sprt` 设置表，加 SPRT 参数                 |
| [src/ORA_RUN_DETECT_ELAP_MODEL.sql](src/ORA_RUN_DETECT_ELAP_MODEL.sql) 及 5 个同构 `*_RUN_DETECT_*_MODEL.sql` | 删除 Skewness 分支链与 while-loop；主检测改 MAD + ESM 残差；告警写 `alert_event` + `alert_context`                                                                                      | 主检测改调 MSET 的 `PREDICTION` / `PREDICTION_PROBABILITY`；合并 5 个文件为 1 个多变量检测过程 |
| [src/ORA_TOPSQL_SKEW_CPU_MODEL.sql](src/ORA_TOPSQL_SKEW_CPU_MODEL.sql) 及 6 个同构                            | 保留做观测，不参与门控                                                                                                                                                            | 删除                                                                        |
| [src/ORA_TOPSQL_ESM_CPU_MODEL.sql](src/ORA_TOPSQL_ESM_CPU_MODEL.sql) 及 6 个同构                              | AWR 分支改指向 `_AWR` 后缀视图与模型名，与实时路径隔离；启用季节项                                                                                                                                | 降格为仅产出可视化 `upper/lower`，不参与告警触发                                           |
| [src/ORA_PRE_DEAL_SQLDATA.sql](src/ORA_PRE_DEAL_SQLDATA.sql)                                              | AWR 冷启动只写 `top_sql_delta_data_awr`，不再混写 `top_sql_delta_data`；新增 counter-reset 检测（参考 Prometheus `rate()`）                                                               | 产出 `top_sql_metrics_gold` 多维特征表供 MSET 使用                                  |
| [src/ORA_CLEAN_DATA.sql](src/ORA_CLEAN_DATA.sql)                                                          | 保留期 10d → 35d（delta）/ 180d（hist）/ 365d（result）                                                                                                                         | 同 Phase 1，新增 MSET 模型 TTL 清理                                               |
| [src/ORA_DETECT_NETWORK_MODEL.sql](src/ORA_DETECT_NETWORK_MODEL.sql)                                      | P0 修 `delete from top_sql_data_temp` → `netwrok_data_temp`；同 Phase 1 改造同步进行                                                                                            | 并入 MSET 主流程作为一维特征                                                         |
| [src/ORA_AWR_CPU_DATA.sql](src/ORA_AWR_CPU_DATA.sql)                                                      | `ration` 阈值 0.3 / 1 外置到 `detect_threshold`                                                                                                                             | 同 Phase 1                                                                 |


---

## 6. 风险与注意事项

- **MSET-SPRT 仅 23ai+ 可用**：19c / 21c 不要尝试"用 OC-SVM 模拟 MSET"—— 残差 + SPRT 的语义用 OC-SVM 无法等价实现。
- **MSET 训练数据质量**：训练窗口必须是"已知正常态"样本。如果把历史异常期直接喂进去，MSET 会把异常学成正常。建议借助 Phase 2 的 `ack_status` 把已确认的误报 / 真异常标注分离后再训。
- **23ai 下依旧受"模型对象爆炸"约束**：SQL 分层（TopN + family + rules）是**必须**的，不是可选优化。
- **ESM 降格后不要误删其数据管道**：告警卡片、巡检报表都依赖 `topsql_esm_data` 的置信带数字做展示，迁移时要做兼容。
- **回测必须上线前做**：Phase 2 搭好 replay 工具后，Phase 3 切 MSET 之前必须在近 3 个月历史上跑一次 PR 曲线对比，避免"换了算法、误报反而涨"（这是 AIOps 改造最常见的翻车模式）。
- **SPRT 参数漂移**：长时间运行后 `alpha / beta` 需要根据 Phase 2 的反馈闭环定期校准；不要当作一次性固定值。

---

## 7. 关键决策一览（FAQ 式总结）

- **Q1：19c 下 ESM + Skewness 的组合是否合理？**
  - A：**不合理**。Skewness 必须删除（统计学与工程学双错）；ESM 必须改 Holt-Winters + 季节项 + 隔离 AWR/实时 + 保留期扩大。
- **Q2：OC-SVM 在 19c 下还能用吗？**
  - A：**可以，但必须正确用**。抛弃"单变量 + 0.0001 离群率 + while-loop 剔 min"这套错误实现，改为**多变量（5 维）+ `PREDICTION_PROBABILITY` + 离群率 0.02–0.05**，且仅作为 TopN SQL 的补充检测器（主检测器用 MAD）。
- **Q3：23ai 的 MSET 是否合适？要不要 `MSET + ESM + Skewness` 组合？**
  - A：**MSET 非常合适，是目标方案**。**不要** `MSET + ESM + Skewness` 组合：MSET 已覆盖 ESM 的检测职能；ESM 保留**仅作可视化**；Skewness 彻底删除。
- **Q4：MSET-only 就够了吗？**
  - A：**检测层够了**，但工程上仍需要：MAD 规则兜底长尾 SQL、ESM 展示用置信带、per-exec × exec_rate 四象限做根因、告警聚合 + 反馈闭环。"MSET + 规则兜底 + 可解释层"才是完整生产方案。
- **Q5：能否跳过 Phase 1，直接等升级 23ai 后上 MSET？**
  - A：**强烈不建议**。Phase 1–2 的工作（特征工程、告警聚合、反馈闭环、保留期扩大、AWR / 实时分离）**与算法无关，是 MSET 能跑好的前提**。直接上 MSET 而不做这些，MSET 的效果也只能达到现在 OC-SVM 同等水平。

---

## 8. 交付物

- **本文档**：[.cursor/plans/src_oracle_algo_refactor.plan.md](.cursor/plans/src_oracle_algo_refactor.plan.md)，作为算法选型与重构路线图的定稿。
- 后续 Phase 1 / Phase 2 / Phase 3 各阶段的**代码级改动**将以独立 PR 分批推进，每次改动单独开计划，本文档只负责**算法选型定稿 + 总体路线图**，不直接承载代码变更。

