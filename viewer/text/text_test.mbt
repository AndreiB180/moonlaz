///|
test "numbers" {
  let counts = [0, 7, 999, 1000, 6416, 123456, 1711112, 0x7fffffff]
  assert_eq(counts.map(@text.grouped), [
    "0", "7", "999", "1,000", "6,416", "123,456", "1,711,112", "2,147,483,647",
  ])
  let decimals : Array[(Double, Int32, String)] = [
    (509992.1, 2, "509992.10"),
    (4872673.31, 2, "4872673.31"),
    (2.675, 0, "3"),
    (-0.05, 1, "-0.1"),
    (-0.04, 1, "0.0"),
    (-12.5, 3, "-12.500"),
    (0.00025, 5, "0.00025"),
    (1.0e20, 2, "100000000000000000000"),
  ]
  for row in decimals {
    let (value, digits, expected) = row
    assert_eq(@text.fixed(value, digits), expected)
  }
  let steps : Array[Double] = [
    1,
    0.1,
    0.01,
    0.001,
    0.00025,
    1.0e-7,
    1.0 / 3,
    20,
  ]
  assert_eq(steps.map(@text.digits_for), [0, 1, 2, 3, 5, 7, 6, 0])
}

///|
test "the language of the browser" {
  let tags = ["zh-CN", "zh", "ZH-TW", "en-US", "de", ""]
  assert_eq(tags.map(tag => @text.Language::of(tag).words().tag), [
    "zh-CN", "zh-CN", "zh-CN", "en", "en", "en",
  ])
  // the button leads to the other language and back again
  for language in ([English, Chinese] : Array[@text.Language]) {
    let other = @text.Language::of(language.words().other_tag)
    assert_true(other != language)
    assert_eq(@text.Language::of(other.words().other_tag), language)
  }
}

///|
let report : @cloud.Report = {
  format: 7,
  count: 1711112,
  shown: 1000000,
  scale: (0.01, 0.01, 0.001),
  low: (527000, 4884031.96, 2078.33),
  high: (527280.44, 4884999.99, 2114.75),
  classes: [(2, 719288), (9, 7118), (40, 1), (200, 960615)],
  modes: [Color, Height, Class, Intensity],
  heights: (2079, 2102.5),
  intensities: (452, 2668),
  seconds: Some(0.838),
}

///|
test "what the page says about a file" {
  @json.json_inspect(@text.Language::English.describe(report), content={
    "facts": [
      ["Points", "1,711,112"],
      ["Shown", "1,000,000"],
      ["Point format", "7"],
      ["Decompression", "838 ms"],
    ],
    "extent": [
      ["X", "527000.00", "527280.44"],
      ["Y", "4884031.96", "4884999.99"],
      ["Z", "2078.330", "2114.750"],
    ],
    "classes": [
      { "code": 2, "name": "Ground", "count": "719,288", "color": "#b58a55" },
      { "code": 9, "name": "Water", "count": "7,118", "color": "#4a90d9" },
      { "code": 40, "name": "Reserved", "count": "1", "color": "#757575" },
      {
        "code": 200,
        "name": "User defined",
        "count": "960,615",
        "color": "#757575",
      },
    ],
    "modes": [
      { "mode": "Color", "name": "Color" },
      { "mode": "Height", "name": "Height" },
      { "mode": "Class", "name": "Class" },
      { "mode": "Intensity", "name": "Intensity" },
    ],
  })
  @json.json_inspect(
    @text.Language::Chinese.describe({
      ..report,
      shown: 1711112,
      seconds: Some(1.5),
    }),
    content={
      "facts": [
        ["点数", "1,711,112"],
        ["点格式", "7"],
        ["解压用时", "1.50 秒"],
      ],
      "extent": [
        ["X", "527000.00", "527280.44"],
        ["Y", "4884031.96", "4884999.99"],
        ["Z", "2078.330", "2114.750"],
      ],
      "classes": [
        { "code": 2, "name": "地面", "count": "719,288", "color": "#b58a55" },
        { "code": 9, "name": "水体", "count": "7,118", "color": "#4a90d9" },
        { "code": 40, "name": "保留", "count": "1", "color": "#757575" },
        {
          "code": 200,
          "name": "自定义",
          "count": "960,615",
          "color": "#757575",
        },
      ],
      "modes": [
        { "mode": "Color", "name": "颜色" },
        { "mode": "Height", "name": "高度" },
        { "mode": "Class", "name": "分类" },
        { "mode": "Intensity", "name": "强度" },
      ],
    },
  )
  // without compression there is no time
  let plain = @text.Language::English.describe({ ..report, seconds: None, })
  assert_eq(plain.facts.map(fact => fact.0), ["Points", "Shown", "Point format"])
}

///|
test "the meaning of the colors" {
  @json.json_inspect(@text.legend(report, Height).unwrap(), content={
    "colors": [
      "#3e4c8a", "#31688e", "#26828e", "#1f9e89", "#35b779", "#6ece58", "#b5de2b",
      "#fde725",
    ],
    "low": "2079.000",
    "high": "2102.500",
  })
  @json.json_inspect(@text.legend(report, Intensity).unwrap(), content={
    "colors": ["#404040", "#ffffff"],
    "low": "452",
    "high": "2668",
  })
  assert_true(@text.legend(report, Class) is None)
  assert_true(@text.legend(report, Color) is None)
}

///|
test "problems" {
  let problems : Array[@cloud.Problem] = [
    NotLas,
    Damaged,
    DamagedAt(0),
    DamagedAt(50000),
    Unsupported,
    TooBig(2147483648),
    NoPoints,
    Unreadable,
    OutOfMemory,
    NoGraphics,
  ]
  let sentences = [
    for problem in problems => {
      (
        @text.Language::English.problem(problem),
        @text.Language::Chinese.problem(problem),
      )
    }
  ]
  debug_inspect(
    sentences,
    content=(
      #|[
      #|  ("This is not a LAS or LAZ file.", "这不是 LAS 或 LAZ 文件。"),
      #|  ("This file is damaged or incomplete.", "这个文件损坏了，或者不完整。"),
      #|  ("This file is damaged or incomplete.", "这个文件损坏了，或者不完整。"),
      #|  (
      #|    "This file is damaged or incomplete. It can be read up to point 50,000.",
      #|    "这个文件损坏了，或者不完整，只能读到第 50,000 个点。",
      #|  ),
      #|  (
      #|    "This file has a point format or a compression that is not supported.",
      #|    "不支持这个文件的点格式或压缩方式。",
      #|  ),
      #|  (
      #|    "This file has 2.0 GB. Only files below 2 GB can be opened.",
      #|    "这个文件有 2.0 GB，只能打开小于 2 GB 的文件。",
      #|  ),
      #|  ("There are no points in this file.", "这个文件里没有点。"),
      #|  ("The file could not be read.", "读取文件失败。"),
      #|  ("There is not enough memory to open this file.", "内存不够，打不开这个文件。"),
      #|  (
      #|    "This browser cannot draw points because WebGL is not available.",
      #|    "这个浏览器用不了 WebGL，画不出点云。",
      #|  ),
      #|]
    ),
  )
}

///|
test "every class has a name" {
  for language in ([English, Chinese] : Array[@text.Language]) {
    let names = [ for code in 0..<256 => language.class_name(code) ]
    assert_true(names.iter().all(name => name != ""))
    assert_eq(names[2] == "Ground", language == English)
    assert_eq(names[63], names[8])
    assert_true(names[64] != names[63] && names[64] == names[255])
  }
}
