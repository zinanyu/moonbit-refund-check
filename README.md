# Refund Check · 退款核对

同一笔 100 元支付，先退 30 元，再退 20 元。导出文件把第二笔退款重复写了一行，按行求和就只剩 30 元。这个工具按流水号及原支付链核对，在这组数据上给出 50 元可计入净额，并标记重复行。

项目面向需要核对收退流水的人。输入一份脱敏 CSV，结果保留物理起始行号和关联行。没有登录、支付接口或自动退款动作。

## 在本机试用

拿到 `refund-check.html` 后，用支持现代 JavaScript 的浏览器打开它，无需启动服务器。首次加载显示带有「虚构示例」标记的门店流水。点击「切换示例」可重现开头的 100 元案例。从「使用说明」下载六列样例，脱敏后按相同格式准备自己的 CSV。

### 从源码生成单文件页面

安装 [MoonBit 工具链](https://www.moonbitlang.com/download/) 和 Node.js 22.13 或更高版本。在仓库根目录执行以下命令。核心仅使用 MoonBit 标准库，无需安装 npm 依赖。

```sh
moon build --target js --release
node tools/pack.mjs
```

打开 `_build/offline/refund-check.html`。首次构建需要完整的 SDK，包括标准库的 NOTICE 和 LICENSE。自定义安装位置时，可将环境变量 `MOON_TOOLCHAIN_ROOT` 指向含 `lib/core` 的 SDK 根目录。页面内嵌四份虚构样例、编译后的 MoonBit 核心和许可文本。打包过程会打印单文件的 SHA-256。

### 快速验收

1. 默认门店样例有 12 行，支付 1,472.80 元，计入退款 50.00 元，净额小计 1,422.80 元。7 行需留意，其中 2 行已计入。
2. 在「暂缓计入」中搜索 `P1003`。第 8 行与第 10 行退款合计 80.01 元，超过第 9 行原支付 0.01 元。打开第 8 行详情，沿关联行回到第 9 行。两笔退款都暂缓。
3. 关闭同单同额提示窗口，复核数从 2 变为 0，净额保持不变。恢复为 2 分钟，导出「需留意记录」可得到表头和 7 行数据。导出不受搜索条件及分页影响。
4. 切换至「分两次部分退款」，确认 4 行中有 3 行计入、1 行重复，净额为 50.00 元。清空后没有上一份文件的汇总。

### 命令行批处理

在完成上述构建后，执行以下命令。第一条返回 JSON，第二条将需要人工核对的行以 CSV 写到标准输出。

```sh
node tools/check.mjs examples/clean.csv
node tools/check.mjs examples/shop.csv --window 120 --format issues
```

`--format` 支持 `json`、`csv` 和 `issues`。退出码 0 表示通过，1 表示存在需留意的记录，2 表示参数、文件或表结构错误。第二条示范命令预期返回 1。不要将标准输出重定向到输入文件本身。

### 自动化验证

在全新检出的仓库里，安装好工具链后执行 `npm test`，也可以直接执行以下等价命令，无需 npm。

```sh
moon check --target js --deny-warn
moon test --target js
moon test --target wasm-gc
moon build --release --target js
node tools/pack.mjs
node --test tests/check.test.mjs tests/offline.test.mjs
node tests/ledgers.mjs
```

基础验证包括 400 次确定性换序、50,000 行的大金额合计、单订单 20,000 笔同额支付、损坏输入和离线脚本比对。离线脚本测试在 Node 里运行打包后的 Worker 代码。另有[浏览器实测记录与复查步骤](docs/browser-checks.md)，包括下载报告的校验值和窄屏布局检查。

最后一条命令用固定种子 20261221 生成 500 份虚构账单，覆盖跨月、跨年、同号冲突、重复导入、退款超出一分及时间倒置。在 0、1、120、86,400 秒四档窗口下，用 BigInt 以分为单位独立求和，逐对比较同单同额支付，核对每行处理结果与关联行。脚本同时检查网页打包代码和 MoonBit 模块的结果是否相同。通过后输出测试样本和 HTML 的 SHA-256，便于复查构建版本。

### 其他样例

| 样例 | 要核对的问题 | 预期结果 |
| --- | --- | --- |
| [partial.csv](examples/partial.csv) | 重复导出的部分退款 | 仅跳过 1 条重复记录 |
| [clean.csv](examples/clean.csv) | 两次退款恰好退完一笔 | 第二笔支付保留，净额 16.60 元 |
| [conflict.csv](examples/conflict.csv) | 支付号相同而金额冲突 | 两笔冲突和一笔关联退款均暂缓 |
| [shop.csv](examples/shop.csv) | 跨月、近时同额、乱序、超退和错单 | 12 行中 7 行计入，其中 2 行需复核。另有 4 行暂缓、1 行跳过 |

## MoonBit 接口

- `audit_csv(source, window_seconds)` 返回 JSON 文本。成功时 `error` 为 null，包含 `summary` 和按输入顺序排列的 `records`。若表结构损坏，`error` 给出原因和行号，`summary` 为 null，`records` 为空。
- `review_csv(source, window_seconds, issues_only)` 输出带 BOM 的 CSV。第三个参数为 true 时保留待复核、暂缓和重复的记录。表结构损坏时返回空字符串。文本型编号和可能被当作公式的原值带有保护前缀。

详见[字段与复核方法](docs/format.md)和[设计决策](docs/decisions.md)。

要在另一个 MoonBit 项目调用这两个函数，可按[本地模块导入示例](docs/local-import.md)从打包产物运行同一份虚构流水，在 JavaScript 和 Wasm GC 下比较净额与重复行。当前采用本地工作区解析依赖。

## 要解决的问题

- 同一流水重复导入，怎样只计算一次，又能证明排除了哪一行？
- 同一流水号下出现两种金额，怎样隔离争议记录，避免顺序决定结果？
- 先导出退款、后导出支付，怎样核对时间、订单归属和多次部分退款的上限？
- 相同订单确实出现两笔不同扣款时，怎样提示核查又保留实际入账？

## 约定

所有时间采用同一时区。金额以正数填写，方向由类型明确，内部按整数分计算。输入仅使用支付和退款两种成功事件，不接受退款申请、取消记录、手续费或多币种混算。核对结果只覆盖文件中提供且能通过校验的记录。

样例全部为虚构数据。请仅在本机打开脱敏文件，不要向代码仓库、问题跟踪页或聊天工具提交真实流水。

## 开发与许可

本项目使用 Codex 辅助实现、编写测试和文档。业务规则与实验结果均可从示例和测试复核。项目源码采用 [MIT 许可](LICENSE)。MoonBit 标准库按其自身的 Apache 2.0 许可分发。
