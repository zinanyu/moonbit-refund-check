# Refund Check · 退款核对

同一笔 100 元支付，先退 30 元，再退 20 元。导出文件把第二笔退款重复写了一行，按行求和就只剩 30 元。这个工具按流水号及原支付链核对，在这组数据上给出 50 元可计入净额，并标记重复行。

项目面向需要核对收退流水的人。输入一份脱敏 CSV，结果保留物理起始行号和关联行。没有登录、支付接口或自动退款动作。

## 运行一次

安装 [MoonBit 工具链](https://www.moonbitlang.com/download/) 和 Node.js 22.13 或更高版本。在仓库根目录执行以下命令。核心仅使用 MoonBit 标准库，无需安装 npm 依赖。

```sh
moon check --target js --deny-warn
moon test --target js
moon test --target wasm-gc
moon build --target js --release
node --input-type=module -e "import {readFileSync} from 'node:fs'; import {audit_csv} from './_build/js/release/build/refund_check.js'; console.log(JSON.parse(audit_csv(readFileSync('examples/partial.csv','utf8'),120)).summary)"
```

最后一条命令应显示 4 条输入、3 条计入、1 条重复，支付 100.00 元，退款 50.00 元，净额 50.00 元。

| 样例 | 要核对的问题 | 预期结果 |
| --- | --- | --- |
| [partial.csv](examples/partial.csv) | 重复导出的部分退款 | 仅跳过 1 条重复记录 |
| [clean.csv](examples/clean.csv) | 两次退款恰好退完一笔 | 第二笔支付保留，净额 16.60 元 |
| [conflict.csv](examples/conflict.csv) | 支付号相同而金额冲突 | 两笔冲突和一笔关联退款均暂缓 |
| [shop.csv](examples/shop.csv) | 跨月、近时同额、乱序、超退和错单 | 12 行中 7 行计入，其中 2 行需复核。另有 4 行暂缓、1 行跳过 |

## 两个接口

- `audit_csv(source, window_seconds)` 返回 JSON 文本。成功时 `error` 为 null，包含 `summary` 和按输入顺序排列的 `records`。若表结构损坏，`error` 给出原因和行号，`summary` 为 null，`records` 为空。
- `review_csv(source, window_seconds, issues_only)` 输出带 BOM 的 CSV。第三个参数为 true 时保留待复核、暂缓和重复的记录。表结构损坏时返回空字符串。文本型编号和可能被当作公式的原值带有保护前缀。

详见[字段与复核方法](docs/format.md)和[设计决策](docs/decisions.md)。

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
