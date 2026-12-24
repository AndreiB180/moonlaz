///|
/// Names of the classes in the LAS specification, in English and Chinese.
let class_names : ReadOnlyArray[(String, String)] = [
  ("Never classified", "从未分类"),
  ("Unclassified", "未分类"),
  ("Ground", "地面"),
  ("Low vegetation", "低矮植被"),
  ("Medium vegetation", "中等植被"),
  ("High vegetation", "高大植被"),
  ("Building", "建筑物"),
  ("Low point", "低噪点"),
  ("Reserved", "保留"),
  ("Water", "水体"),
  ("Rail", "铁路"),
  ("Road surface", "路面"),
  ("Overlap", "重叠"),
  ("Wire guard", "地线"),
  ("Wire conductor", "导线"),
  ("Transmission tower", "输电塔"),
  ("Wire connector", "绝缘子"),
  ("Bridge deck", "桥面"),
  ("High noise", "高噪点"),
  ("Overhead structure", "架空结构"),
  ("Ignored ground", "忽略的地面"),
  ("Snow", "雪"),
  ("Temporal exclusion", "时相排除"),
]

///|
pub fn Language::class_name(self : Language, code : Int32) -> String {
  let (english, chinese) = match class_names.get(code) {
    Some(names) => names
    None =>
      if code < 64 {
        ("Reserved", "保留")
      } else {
        ("User defined", "自定义")
      }
  }
  self.choose(english, chinese)
}
