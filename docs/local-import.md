# 在另一个 MoonBit 项目里核对一笔退款

这条路径用于检验实际打包产物。只需要本机已安装的 MoonBit 工具链，使用仓库中的虚构数据，不需要账号。当前模块标识为 `local/refund_check`，尚未在 Mooncakes 发布。

## 生成和检查本地压缩包

在仓库根目录执行以下命令。

```sh
moon package --frozen --list
```

检查清单中只有项目源码、接口、元数据、说明、网页、测试与四份虚构样例。压缩包在 `_build/publish/` 下。项目里的 `.moonignore` 只允许列出的相对路径打包。它不能识别文件内容，不要用个人数据覆盖任何样例。发布前仍应逐项核对清单。

## 准备两个本地模块

在另一个空目录中创建 `lib/` 和 `consumer/`，把上一步得到的模块 ZIP 解压到 `lib/`。确保 `lib/moon.mod` 存在。另建四个纯文本文件，均保存为 UTF-8。

在空目录根部新建 `moon.work`，让 MoonBit 从解压目录解析依赖。

```toml
members = [ "lib", "consumer" ]
```

在 `consumer/moon.mod` 声明使用这个模块。

```moonbit
name = "local/test_consumer"
version = "0.1.0"
import { "local/refund_check@0.1.0" }
```

在 `consumer/moon.pkg` 引入包并声明可执行入口。

```moonbit
import { "local/refund_check" }
pkgtype(kind: "executable")
```

在 `consumer/main.mbt` 分别调用两个公开函数。

```moonbit
fn main {
  let sample =
    #|流水号,订单号,类型,金额,原支付流水号,时间
    #|S001,ORD-001,支付,100.00,,2026-06-18 09:02:10
    #|R001,ORD-001,退款,30.00,S001,2026-06-18 10:20:00
    #|R002,ORD-001,退款,20.00,S001,2026-06-20 13:24:00
    #|R002,ORD-001,退款,20.00,S001,2026-06-20 13:24:00
  println(@refund_check.audit_csv(sample, 120))
  println(@refund_check.review_csv(sample, 120, true))
}
```

## 核对两种后端

从 `consumer/` 目录执行下列命令。

```sh
moon check --target js --deny-warn --frozen
moon run . --target js --frozen
moon run . --target wasm-gc --frozen
```

两次运行均应得到一行 JSON 和一份只包含异常的 CSV。JSON 的 `summary` 有 4 条输入、3 条计入、1 条跳过，`net` 的字符串值为 `50.00`。CSV 除表头外只有第 5 行的重复退款，原因代码为 `REPEATED_ROW`，关联第 4 行。删掉最后一行再运行，净额应保持不变，CSV 仅保留表头。

如果更改了模块名或版本，同步更新示例中的导入路径和版本。模块名的最后一段决定默认的包别名。相关配置见 [MoonBit 模块文档](https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html)。
