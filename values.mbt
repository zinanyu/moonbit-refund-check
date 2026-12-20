///|
/// An accepted record has at most 10 whole digits, two cents digits and
/// a positive amount. At 50,000 records even the worst sum fits in Int64.
fn read_cents(raw : String) -> Int64? {
  if raw.is_empty() || raw.length() > 13 {
    return None
  }
  let mut whole = 0L
  let mut fraction = 0
  let mut whole_count = 0
  let mut decimals = -1
  for ch in raw {
    if ch == '.' && decimals == -1 && whole_count > 0 {
      decimals = 0
    } else if ch.is_ascii_digit() {
      let d = ch.to_int() - 48
      if decimals < 0 {
        whole_count += 1
        if whole_count > 10 {
          return None
        }
        whole = whole * 10L + d.to_int64()
      } else {
        decimals += 1
        if decimals > 2 {
          return None
        }
        fraction = fraction * 10 + d
      }
    } else {
      return None
    }
  }
  if decimals == 0 {
    return None
  }
  if decimals == 1 {
    fraction *= 10
  }
  let total = whole * 100L + fraction.to_int64()
  if total == 0L {
    None
  } else {
    Some(total)
  }
}

///|
/// A decimal string preserves exact cents even on JS hosts with 53-bit numbers.
fn money(cents : Int64) -> String {
  let sign = if cents < 0L { "-" } else { "" }
  let n = if cents < 0L { -cents } else { cents }
  "\{sign}\{n / 100L}.\{n / 10L % 10L}\{n % 10L}"
}

///|
fn decimal_at(s : String, start : Int32, size : Int32) -> Int32 {
  let mut value = 0
  for i = start; i < start + size; i = i + 1 {
    let d = s[i].to_int() - 48
    if d < 0 || d > 9 {
      return -1
    }
    value = value * 10 + d
  }
  value
}

///|
/// Seconds since 0001-01-01. No timezone conversion or locale parsing.
fn stamp(s : String) -> Int64? {
  if s.length() != 19 ||
    s[4].to_int() != 45 ||
    s[7].to_int() != 45 ||
    (s[10].to_int() != 32 && s[10].to_int() != 84) ||
    s[13].to_int() != 58 ||
    s[16].to_int() != 58 {
    return None
  }
  let year = decimal_at(s, 0, 4)
  let month = decimal_at(s, 5, 2)
  let day = decimal_at(s, 8, 2)
  let hh = decimal_at(s, 11, 2)
  let mm = decimal_at(s, 14, 2)
  let ss = decimal_at(s, 17, 2)
  if year < 1 ||
    month < 1 ||
    month > 12 ||
    day < 1 ||
    hh < 0 ||
    hh >= 24 ||
    mm < 0 ||
    mm >= 60 ||
    ss < 0 ||
    ss >= 60 {
    return None
  }
  let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let feb = if leap { 29 } else { 28 }
  let lens : FixedArray[Int32] = [
    31, feb, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31,
  ]
  if day > lens[month - 1] {
    return None
  }
  let y = year - 1
  let mut days = y * 365 + y / 4 - y / 100 + y / 400 + day - 1
  for i in 0..<(month - 1) {
    days += lens[i]
  }
  Some(days.to_int64() * 86400L + (hh * 3600 + mm * 60 + ss).to_int64())
}

///|
/// Identifiers are opaque. Never silently merge "01" and "1", fold case,
/// truncate an ID or ignore stray leading/trailing spaces.
fn valid_id(s : String) -> Bool {
  if s.is_empty() || s.length() > 80 || s.trim().length() != s.length() {
    return false
  }
  for c in s {
    let v = c.to_int()
    if c.is_control() ||
      (v >= 0x200b && v <= 0x200f) ||
      (v >= 0x2028 && v <= 0x202e) ||
      (v >= 0x2060 && v <= 0x206f) ||
      v == 0xfeff ||
      v == 0xfffd {
      return false
    }
  }
  true
}
