#!/usr/bin/env python3
"""自检：解析手写的 project.pbxproj，确认对象引用完整、文件齐全、构建阶段覆盖全部源文件。

本机没有 Xcode，所以用一个最小的 OpenStep plist 解析器做结构校验，
等价于 Xcode 打开工程时的第一道检查（引用完整性）。
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# v1.1 版本断言（T01/T10）：工程文件、Info.plist、workflow 三处必须一致
EXPECTED_MARKETING_VERSION = "3.0.10"
EXPECTED_BUILD = "15"
PBX = os.path.join(ROOT, "Monitor.xcodeproj", "project.pbxproj")


# ---------------- 极简 OpenStep plist 解析 ----------------
class Parser:
    def __init__(self, text):
        self.t = text
        self.i = 0

    def skip(self):
        while self.i < len(self.t):
            c = self.t[self.i]
            if c in " \t\r\n":
                self.i += 1
            elif self.t.startswith("//", self.i):
                while self.i < len(self.t) and self.t[self.i] != "\n":
                    self.i += 1
            elif self.t.startswith("/*", self.i):
                end = self.t.find("*/", self.i)
                self.i = len(self.t) if end < 0 else end + 2
            else:
                return

    def parse(self):
        self.skip()
        value = self.value()
        return value

    def value(self):
        self.skip()
        c = self.t[self.i]
        if c == "{":
            return self.dictionary()
        if c == "(":
            return self.array()
        if c == '"':
            return self.quoted()
        return self.bare()

    def dictionary(self):
        assert self.t[self.i] == "{"
        self.i += 1
        out = {}
        while True:
            self.skip()
            if self.t[self.i] == "}":
                self.i += 1
                return out
            key = self.value()
            self.skip()
            assert self.t[self.i] == "=", "expected = at %d" % self.i
            self.i += 1
            val = self.value()
            self.skip()
            assert self.t[self.i] == ";", "expected ; at %d near %r" % (self.i, self.t[self.i:self.i + 40])
            self.i += 1
            out[key] = val

    def array(self):
        assert self.t[self.i] == "("
        self.i += 1
        out = []
        while True:
            self.skip()
            if self.t[self.i] == ")":
                self.i += 1
                return out
            out.append(self.value())
            self.skip()
            if self.t[self.i] == ",":
                self.i += 1

    def quoted(self):
        assert self.t[self.i] == '"'
        self.i += 1
        buf = []
        while self.t[self.i] != '"':
            if self.t[self.i] == "\\":
                self.i += 1
            buf.append(self.t[self.i])
            self.i += 1
        self.i += 1
        return "".join(buf)

    def bare(self):
        start = self.i
        while self.i < len(self.t) and (self.t[self.i].isalnum() or self.t[self.i] in "_$./-+<>"):
            self.i += 1
        if start == self.i:
            raise AssertionError("empty token at %d: %r" % (self.i, self.t[self.i:self.i + 40]))
        return self.t[start:self.i]


def main():
    problems = []
    text = open(PBX, encoding="utf-8").read()
    if not text.startswith("// !$*UTF8*$!"):
        problems.append("缺少 UTF8 头")
    data = Parser(text).parse()
    objects = data["objects"]
    root = data["rootObject"]

    if root not in objects:
        problems.append("rootObject %s 不存在" % root)

    # 1) 所有形如 24 位 hex 的引用都必须有对应对象
    referenced = set()
    def walk(node, path):
        if isinstance(node, dict):
            for k, v in node.items():
                walk(v, path + [str(k)])
        elif isinstance(node, list):
            for idx, v in enumerate(node):
                walk(v, path + [str(idx)])
        elif isinstance(node, str) and re.fullmatch(r"[0-9A-F]{24}", node):
            referenced.add(node)
    walk(objects, [])

    for ref in sorted(referenced):
        if ref not in objects:
            problems.append("悬空引用 %s" % ref)

    # 2) 每个对象都必须被引用（rootObject 除外）
    all_ids = set(objects.keys())
    orphans = all_ids - referenced - {root}
    if orphans:
        for o in sorted(orphans):
            problems.append("未被引用的对象 %s (%s)" % (o, objects[o].get("isa")))

    # 3) 解析文件路径，确认磁盘存在
    def path_of(oid):
        obj = objects[oid]
        return obj.get("path") or obj.get("name") or ""

    ref_path = {}

    def resolve(group_id, prefix):
        """递归收集 group 下的相对路径，同时建立 ref -> 相对路径映射。"""
        obj = objects[group_id]
        base = os.path.join(prefix, obj.get("path", "")) if obj.get("path") else prefix
        results = []
        for child in obj.get("children", []):
            cobj = objects[child]
            if cobj["isa"] == "PBXGroup":
                results.extend(resolve(child, base))
            elif cobj["isa"] == "PBXFileReference":
                if cobj.get("sourceTree") == "BUILT_PRODUCTS_DIR":
                    continue
                rel = os.path.normpath(os.path.join(base, cobj.get("path", "")))
                ref_path[child] = rel
                results.append(rel)
        return results

    project = objects[root]
    files = resolve(project["mainGroup"], "")
    for rel in files:
        if not os.path.exists(os.path.join(ROOT, rel)):
            problems.append("工程引用的文件不存在：%s" % rel)

    # 4) Sources 阶段覆盖全部 .swift
    target_id = project["targets"][0]
    target = objects[target_id]
    phases = target["buildPhases"]
    source_files = set()
    resource_files = set()
    for ph in phases:
        pobj = objects[ph]
        if pobj["isa"] == "PBXSourcesBuildPhase":
            for bf in pobj["files"]:
                ref = objects[bf]["fileRef"]
                source_files.add(ref_path.get(ref, path_of(ref)))
        if pobj["isa"] == "PBXResourcesBuildPhase":
            for bf in pobj["files"]:
                ref = objects[bf]["fileRef"]
                resource_files.add(ref_path.get(ref, path_of(ref)))

    on_disk = set()
    for dirpath, _d, filenames in os.walk(os.path.join(ROOT, "Monitor")):
        for fn in filenames:
            if fn.endswith(".swift"):
                on_disk.add(os.path.relpath(os.path.join(dirpath, fn), ROOT))

    for missing in sorted(on_disk - source_files):
        problems.append("源文件未加入 Sources 阶段：%s" % missing)
    for extra in sorted(source_files - on_disk):
        problems.append("Sources 阶段有磁盘上不存在的文件：%s" % extra)

    if not any(r.endswith("Assets.xcassets") for r in resource_files):
        problems.append("Assets.xcassets 未加入 Resources 阶段")

    # 5) 关键 build settings
    settings = {}
    cfg_list = objects[target["buildConfigurationList"]]
    for cfg_id in cfg_list["buildConfigurations"]:
        cfg = objects[cfg_id]
        settings[cfg["name"]] = cfg["buildSettings"]

    for name in ("Debug", "Release"):
        s = settings.get(name)
        if not s:
            problems.append("缺少 %s 配置" % name)
            continue
        checks = {
            "PRODUCT_BUNDLE_IDENTIFIER": "fun.purefeed.monitor",
            "MARKETING_VERSION": EXPECTED_MARKETING_VERSION,
            "CURRENT_PROJECT_VERSION": EXPECTED_BUILD,
            "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
            "INFOPLIST_FILE": "Monitor/Info.plist",
            "GENERATE_INFOPLIST_FILE": "NO",
            "SWIFT_VERSION": "5.0",
            "SDKROOT": "iphoneos",
        }
        for key, want in checks.items():
            got = s.get(key)
            if got is None:
                # SDKROOT 在 project 级
                proj_settings = settings_of(objects, objects[root]["buildConfigurationList"], name)
                got = proj_settings.get(key)
            if got != want:
                problems.append("%s: %s = %r，期望 %r" % (name, key, got, want))

    # 5.1) Info.plist 版本必须与 build settings 一致
    plist_path = os.path.join(ROOT, "Monitor", "Info.plist")
    if os.path.exists(plist_path):
        ptext = open(plist_path, encoding="utf-8").read()
        short = re.search(r"<key>CFBundleShortVersionString</key>\s*<string>([^<]*)</string>", ptext)
        build = re.search(r"<key>CFBundleVersion</key>\s*<string>([^<]*)</string>", ptext)
        if not short or short.group(1) != EXPECTED_MARKETING_VERSION:
            problems.append("Info.plist CFBundleShortVersionString = %r，期望 %r"
                            % (short.group(1) if short else None, EXPECTED_MARKETING_VERSION))
        if not build or build.group(1) != EXPECTED_BUILD:
            problems.append("Info.plist CFBundleVersion = %r，期望 %r"
                            % (build.group(1) if build else None, EXPECTED_BUILD))
    else:
        problems.append("缺少 Monitor/Info.plist")

    # 6) scheme 存在且指向正确 target
    scheme = os.path.join(ROOT, "Monitor.xcodeproj", "xcshareddata", "xcschemes", "Monitor.xcscheme")
    if not os.path.exists(scheme):
        problems.append("缺少共享 scheme Monitor.xcscheme")
    else:
        stext = open(scheme, encoding="utf-8").read()
        if target_id not in stext:
            problems.append("scheme 的 BlueprintIdentifier 与 target 不一致")
        if "__TARGET_ID__" in stext:
            problems.append("scheme 里还有未替换的占位符")

    # 7) 状态文案覆盖（V11-02）：后端可能返回的每个状态都必须在 StatusPalette 有中文标签，
    #    否则 UI 会把英文原样漏出去（v1.1 验收时 `recent` 就是这么漏的）。
    problems.extend(check_status_labels())

    print("对象数：%d，被引用：%d，工程内文件：%d，源文件：%d，资源：%d"
          % (len(objects), len(referenced), len(files), len(source_files), len(resource_files)))
    if problems:
        print("\n发现 %d 个问题：" % len(problems))
        for p in problems:
            print("  ✗ " + p)
        return 1
    print("\n✓ pbxproj 引用完整，文件齐全，构建阶段覆盖全部源文件")
    print("✓ 状态文案覆盖完整（含 recent/completed）")
    return 0


# 后端会返回的状态值（company 员工状态机 + 通用健康状态）。
# 与 server-monitor/monitor.py 的 _employee_status 保持一致，新增状态必须同步这里和 Theme.swift。
REQUIRED_STATUS_LABELS = [
    "working", "recent", "completed", "idle", "unknown",
    "green", "yellow", "red", "degraded", "stale",
    "active", "enabled", "disabled", "down", "warning", "critical",
    "info", "error",
]


def check_status_labels():
    """StatusPalette.label 必须为每个后端状态给出中文，且不能只是回退原文。"""
    out = []
    path = os.path.join(ROOT, "Monitor", "Design", "Theme.swift")
    if not os.path.exists(path):
        return ["缺少 Monitor/Design/Theme.swift"]
    text = open(path, encoding="utf-8").read()
    m = re.search(r"static func label\(for raw: String\?\) -> String \{(.*?)\n    \}",
                  text, re.S)
    if not m:
        return ["Theme.swift 里找不到 StatusPalette.label"]
    body = m.group(1)
    cases = dict(re.findall(r'case "([a-z_]+)":\s*return "([^"]*)"', body))
    for raw in REQUIRED_STATUS_LABELS:
        label = cases.get(raw)
        if label is None:
            out.append("StatusPalette.label 缺少 %r（UI 会漏出英文原文）" % raw)
        elif not re.search(r"[一-龥]", label):
            out.append("StatusPalette.label 的 %r 文案不是中文：%r" % (raw, label))
    return out


def settings_of(objects, list_id, cfg_name):
    for cfg_id in objects[list_id]["buildConfigurations"]:
        cfg = objects[cfg_id]
        if cfg["name"] == cfg_name:
            return cfg["buildSettings"]
    return {}


if __name__ == "__main__":
    sys.exit(main())
