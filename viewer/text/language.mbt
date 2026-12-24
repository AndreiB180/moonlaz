///|
/// The languages of the page.
#derive(Eq, Debug)
pub(all) enum Language {
  English
  Chinese
}

///|
/// The language for a tag like `zh-CN`. English is for everybody else.
pub fn Language::of(tag : String) -> Language {
  if tag.to_lower().has_prefix("zh") {
    Chinese
  } else {
    English
  }
}

///|
fn Language::choose(
  self : Language,
  english : String,
  chinese : String,
) -> String {
  match self {
    English => english
    Chinese => chinese
  }
}

///|
/// The words of the page that never change. Both languages are values of this type,
/// so the compiler notices if a translation is missing.
#derive(ToJson)
pub struct Words {
  /// The tag of the language itself.
  tag : String
  title : String
  open : String
  sample : String
  /// The name of the other language and its tag.
  other : String
  other_tag : String
  prompt : String
  reading : String
  color_by : String
  points : String
  shown : String
  format : String
  time : String
  lowest : String
  highest : String
  classes : String
}

///|
let english : Words = {
  tag: "en",
  title: "moonlaz: LAS and LAZ viewer",
  open: "Open file",
  sample: "Open sample",
  other: "中文",
  other_tag: "zh-CN",
  prompt: "Drop or choose a .las or .laz file to open it on this device",
  reading: "Reading",
  color_by: "Color by",
  points: "Points",
  shown: "Shown",
  format: "Point format",
  time: "Decompression",
  lowest: "Min",
  highest: "Max",
  classes: "Class",
}

///|
let chinese : Words = {
  tag: "zh-CN",
  title: "moonlaz：LAS、LAZ 点云查看",
  open: "打开文件",
  sample: "打开示例",
  other: "English",
  other_tag: "en",
  prompt: "拖入或选择 .las、.laz 文件，在本机打开",
  reading: "正在读取",
  color_by: "着色",
  points: "点数",
  shown: "抽稀后显示",
  format: "点格式",
  time: "解压用时",
  lowest: "最小",
  highest: "最大",
  classes: "分类",
}

///|
pub fn Language::words(self : Language) -> Words {
  match self {
    English => english
    Chinese => chinese
  }
}

///|
pub fn Language::mode(self : Language, mode : @cloud.Mode) -> String {
  match mode {
    Height => self.choose("Height", "高度")
    Class => self.choose("Class", "分类")
    Intensity => self.choose("Intensity", "强度")
    Color => self.choose("Color", "颜色")
  }
}

///|
/// A sentence that says why a file is not shown.
pub fn Language::problem(self : Language, problem : @cloud.Problem) -> String {
  match problem {
    NotLas =>
      self.choose(
        "This is not a LAS or LAZ file.", "这不是 LAS 或 LAZ 文件。",
      )
    Damaged | DamagedAt(0) =>
      self.choose(
        "This file is damaged or incomplete.", "这个文件损坏了，或者不完整。",
      )
    DamagedAt(point) =>
      self.choose(
        "This file is damaged or incomplete. It can be read up to point \{grouped(point)}.",
        "这个文件损坏了，或者不完整，只能读到第 \{grouped(point)} 个点。",
      )
    Unsupported =>
      self.choose(
        "This file has a point format or a compression that is not supported.", "不支持这个文件的点格式或压缩方式。",
      )
    TooBig(size) => {
      let size = fixed(size / 1073741824, 1)
      self.choose(
        "This file has \{size} GB. Only files below 2 GB can be opened.",
        "这个文件有 \{size} GB，只能打开小于 2 GB 的文件。",
      )
    }
    NoPoints =>
      self.choose(
        "There are no points in this file.", "这个文件里没有点。",
      )
    Unreadable =>
      self.choose("The file could not be read.", "读取文件失败。")
    OutOfMemory =>
      self.choose(
        "There is not enough memory to open this file.", "内存不够，打不开这个文件。",
      )
    NoGraphics =>
      self.choose(
        "This browser cannot draw points because WebGL is not available.", "这个浏览器用不了 WebGL，画不出点云。",
      )
  }
}
