///|
/// All advice stays next to the policy, shared by JSON and CSV reports.
fn input_message(code : String) -> String {
  match code {
    "WINDOW" => "提示窗口应为 0 至 86400 秒的整数。"
    "FILE_SIZE" => "文件超过上限，请按完整订单分批核对。"
    "ROW_LIMIT" => "数据超过 50,000 行，请按完整订单分批核对。"
    "FIELD_SIZE" =>
      "单个字段过长。请删除多余说明，检查引号是否配对。"
    "FIELD_COUNT" =>
      "每行应有 6 列。请检查分隔符或下载样例对照。"
    "HEADER" =>
      "表头缺失、重复或包含未知列。请只保留规定的 6 列。"
    "OPEN_QUOTE" => "引号未闭合，请从这条记录的起始行检查。"
    "UNEXPECTED_QUOTE" =>
      "普通字段中出现了引号，请使用 CSV 双引号转义。"
    "TRAILING_CHAR" =>
      "结束引号后还有其它字符，请检查字段分隔符。"
    "INVALID_TEXT" =>
      "检测到空字符，请另存为 UTF-8 编码的 CSV 文件。"
    "NO_DATA" =>
      "没有找到数据行，请保留一行表头和至少一条流水。"
    _ => "无法安全读取此文件。"
  }
}

///|
fn reason(r : Record) -> String {
  let peer = r.peer
  match r.code {
    "EVENT_ID" =>
      "检查流水号是否为空、过长或含首尾空格和不可见字符。"
    "ORDER_ID" =>
      "检查订单号是否为空、过长或含首尾空格和不可见字符。"
    "KIND" => "类型只接受支付、退款、PAY 或 REFUND。"
    "AMOUNT" =>
      "填写正金额，整数最多 10 位，小数最多 2 位，不加符号或千分位。"
    "TIME" => "核对日期和时间，按 YYYY-MM-DD HH:MM:SS 填写。"
    "PAY_REFERENCE" =>
      "支付行的原支付流水号应留空，请核对交易方向。"
    "ORIGINAL_ID" =>
      "退款缺少有效的原支付流水号，请从支付渠道查回。"
    "SELF_REFERENCE" =>
      "退款不能引用自身，请核对原支付流水号。"
    "ID_CONFLICT" =>
      "同一流水号与第 \{peer} 行内容不同，整组暂缓计入。"
    "REPEATED_ROW" =>
      "与第 \{peer} 行是同一事件，本行不再重复计算。"
    "MISSING_PAYMENT" =>
      "找不到原支付，请补入对应流水并检查跨月记录。"
    "UNUSABLE_PAYMENT" =>
      "原支付第 \{peer} 行未通过核对，请先修正原记录。"
    "NOT_PAYMENT" => "第 \{peer} 行是退款，请改为引用支付流水。"
    "ORDER_MISMATCH" =>
      "与原支付第 \{peer} 行订单号不同，请核对归属。"
    "BEFORE_PAYMENT" =>
      "时间早于第 \{peer} 行的原支付，请核对时间和时区。"
    "OVER_REFUND" => {
      let total = money(r.linked_total.unwrap_or(0L))
      "关联退款共 \{total} 元，超过第 \{peer} 行支付额，整组退款暂缓计入。"
    }
    "NEAR_PAYMENT" => {
      let gap = r.gap.unwrap_or(0)
      "与第 \{peer} 行同单同额，相隔 \{gap} 秒。两笔均保留，请核实是否分次支付。"
    }
    "PAY_OK" => "支付已计入。"
    "REFUND_OK" => "已匹配第 \{peer} 行支付。"
    _ => "需要人工核对。"
  }
}
