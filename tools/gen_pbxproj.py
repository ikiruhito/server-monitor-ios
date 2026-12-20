#!/usr/bin/env python3
"""生成 Monitor.xcodeproj/project.pbxproj（手写工程文件，不依赖 XcodeGen/Tuist）。

用法：
    python3 tools/gen_pbxproj.py

产物是确定性的：每次运行都会重新扫描 Monitor/ 下的 .swift 与资源，
按固定规则分配 24 位十六进制对象 ID，方便 diff。
"""
import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = "Monitor"
BUNDLE_ID = "fun.purefeed.monitor"
DEPLOYMENT_TARGET = "17.0"
SWIFT_VERSION = "5.0"

# (源文件相对路径) —— 顺序即 Xcode 中的显示顺序
SOURCES = [
    "Monitor/App/MonitorApp.swift",
    "Monitor/Design/Theme.swift",
    "Monitor/Design/Glass.swift",
    "Monitor/Models/Models.swift",
    "Monitor/Models/V22Models.swift",
    "Monitor/Models/V3Models.swift",
    "Monitor/Models/SuperAppModels.swift",
    "Monitor/Networking/APIClient.swift",
    "Monitor/Networking/BiometricAuth.swift",
    "Monitor/Networking/Keychain.swift",
    "Monitor/Store/AppStore.swift",
    "Monitor/Store/AppStoreV22.swift",
    "Monitor/Store/SuperAppStore.swift",
    "Monitor/Store/SuperAppOverviewStore.swift",
    "Monitor/Support/Formatters.swift",
    "Monitor/Support/NotificationManager.swift",
    "Monitor/Views/Components.swift",
    "Monitor/Views/OverviewView.swift",
    "Monitor/Views/LogsView.swift",
    "Monitor/Views/APIView.swift",
    "Monitor/Views/CompanyView.swift",
    "Monitor/Views/SettingsView.swift",
    "Monitor/Views/V22Components.swift",
    "Monitor/Views/ServicesView.swift",
    "Monitor/Views/ManagementViews.swift",
    "Monitor/Views/HistoryDetailView.swift",
    "Monitor/Views/PriorityViews.swift",
    "Monitor/Views/CollaborationGraphView.swift",
    "Monitor/Views/ServerControlCard.swift",
    "Monitor/Views/V3Views.swift",
    "Monitor/Views/LifeOSViews.swift",
    "Monitor/Views/SuperAppRootView.swift",
    "Monitor/Views/DispatchVizView.swift",
]

RESOURCES = ["Monitor/Assets.xcassets"]

GROUPS = {
    "App": ["Monitor/App/MonitorApp.swift"],
    "Design": ["Monitor/Design/Theme.swift", "Monitor/Design/Glass.swift"],
    "Models": ["Monitor/Models/Models.swift", "Monitor/Models/V22Models.swift", "Monitor/Models/V3Models.swift", "Monitor/Models/SuperAppModels.swift"],
    "Networking": ["Monitor/Networking/APIClient.swift", "Monitor/Networking/BiometricAuth.swift", "Monitor/Networking/Keychain.swift"],
    "Store": ["Monitor/Store/AppStore.swift", "Monitor/Store/AppStoreV22.swift", "Monitor/Store/SuperAppStore.swift", "Monitor/Store/SuperAppOverviewStore.swift"],
    "Support": ["Monitor/Support/Formatters.swift", "Monitor/Support/NotificationManager.swift"],
    "Views": [
        "Monitor/Views/Components.swift",
        "Monitor/Views/OverviewView.swift",
        "Monitor/Views/LogsView.swift",
        "Monitor/Views/APIView.swift",
        "Monitor/Views/CompanyView.swift",
        "Monitor/Views/SettingsView.swift",
        "Monitor/Views/V22Components.swift",
        "Monitor/Views/ServicesView.swift",
        "Monitor/Views/ManagementViews.swift",
        "Monitor/Views/HistoryDetailView.swift",
        "Monitor/Views/PriorityViews.swift",
        "Monitor/Views/CollaborationGraphView.swift",
        "Monitor/Views/ServerControlCard.swift",
        "Monitor/Views/V3Views.swift",
        "Monitor/Views/LifeOSViews.swift",
        "Monitor/Views/SuperAppRootView.swift",
        "Monitor/Views/DispatchVizView.swift",
    ],
}

_used = {}


def oid(kind, name):
    """稳定的 24 位十六进制对象 ID。"""
    seed = f"{kind}:{name}".encode()
    digest = hashlib.sha1(seed).hexdigest().upper()[:22]
    candidate = "A1" + digest
    while candidate in _used and _used[candidate] != (kind, name):
        digest = hashlib.sha1(digest.encode()).hexdigest().upper()[:22]
        candidate = "A1" + digest
    _used[candidate] = (kind, name)
    return candidate


def check_files():
    missing = [p for p in SOURCES + RESOURCES if not os.path.exists(os.path.join(ROOT, p))]
    if not os.path.exists(os.path.join(ROOT, "Monitor/Info.plist")):
        missing.append("Monitor/Info.plist")
    if missing:
        print("缺少文件：", file=sys.stderr)
        for m in missing:
            print("  " + m, file=sys.stderr)
        sys.exit(1)
    # 反向检查：磁盘上存在但未登记的 .swift
    registered = set(SOURCES)
    for dirpath, _dirnames, filenames in os.walk(os.path.join(ROOT, "Monitor")):
        for fn in filenames:
            if not fn.endswith(".swift"):
                continue
            rel = os.path.relpath(os.path.join(dirpath, fn), ROOT)
            if rel not in registered:
                print("警告：未登记到工程的源文件 %s" % rel, file=sys.stderr)


def build():
    check_files()

    lines = []
    add = lines.append

    file_refs = {}      # path -> fileRef id
    build_files = {}    # path -> buildFile id

    for path in SOURCES:
        name = os.path.basename(path)
        ref = oid("fileref", path)
        bf = oid("buildfile", path)
        file_refs[path] = ref
        build_files[path] = bf

    res_refs = {}
    res_build = {}
    for path in RESOURCES:
        ref = oid("fileref", path)
        bf = oid("buildfile", path)
        res_refs[path] = ref
        res_build[path] = bf

    info_ref = oid("fileref", "Monitor/Info.plist")
    product_ref = oid("productref", "Monitor.app")

    target = oid("target", APP)
    project = oid("project", APP)
    main_group = oid("group", "main")
    app_group = oid("group", "Monitor")
    products_group = oid("group", "Products")
    sources_phase = oid("phase", "sources")
    frameworks_phase = oid("phase", "frameworks")
    resources_phase = oid("phase", "resources")
    config_list_project = oid("configlist", "project")
    config_list_target = oid("configlist", "target")
    cfg_proj_debug = oid("config", "proj-debug")
    cfg_proj_release = oid("config", "proj-release")
    cfg_tgt_debug = oid("config", "tgt-debug")
    cfg_tgt_release = oid("config", "tgt-release")

    subgroup_ids = {name: oid("group", "dir:" + name) for name in GROUPS}

    add("// !$*UTF8*$!")
    add("{")
    add("\tarchiveVersion = 1;")
    add("\tclasses = {")
    add("\t};")
    add("\tobjectVersion = 56;")
    add("\tobjects = {")

    # ---- PBXBuildFile ----
    add("")
    add("/* Begin PBXBuildFile section */")
    for path in SOURCES:
        add("\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
            % (build_files[path], os.path.basename(path), file_refs[path], os.path.basename(path)))
    for path in RESOURCES:
        add("\t\t%s /* %s in Resources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
            % (res_build[path], os.path.basename(path), res_refs[path], os.path.basename(path)))
    add("/* End PBXBuildFile section */")

    # ---- PBXFileReference ----
    add("")
    add("/* Begin PBXFileReference section */")
    add("\t\t%s /* Monitor.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; "
        "includeInIndex = 0; path = Monitor.app; sourceTree = BUILT_PRODUCTS_DIR; };" % product_ref)
    for path in SOURCES:
        add("\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; "
            "path = %s; sourceTree = \"<group>\"; };"
            % (file_refs[path], os.path.basename(path), os.path.basename(path)))
    for path in RESOURCES:
        add("\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; "
            "path = %s; sourceTree = \"<group>\"; };"
            % (res_refs[path], os.path.basename(path), os.path.basename(path)))
    add("\t\t%s /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; "
        "path = Info.plist; sourceTree = \"<group>\"; };" % info_ref)
    add("/* End PBXFileReference section */")

    # ---- PBXFrameworksBuildPhase ----
    add("")
    add("/* Begin PBXFrameworksBuildPhase section */")
    add("\t\t%s /* Frameworks */ = {" % frameworks_phase)
    add("\t\t\tisa = PBXFrameworksBuildPhase;")
    add("\t\t\tbuildActionMask = 2147483647;")
    add("\t\t\tfiles = (")
    add("\t\t\t);")
    add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    add("\t\t};")
    add("/* End PBXFrameworksBuildPhase section */")

    # ---- PBXGroup ----
    add("")
    add("/* Begin PBXGroup section */")
    add("\t\t%s = {" % main_group)
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    add("\t\t\t\t%s /* Monitor */," % app_group)
    add("\t\t\t\t%s /* Products */," % products_group)
    add("\t\t\t);")
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")

    add("\t\t%s /* Monitor */ = {" % app_group)
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    for name in GROUPS:
        add("\t\t\t\t%s /* %s */," % (subgroup_ids[name], name))
    add("\t\t\t\t%s /* Assets.xcassets */," % res_refs["Monitor/Assets.xcassets"])
    add("\t\t\t\t%s /* Info.plist */," % info_ref)
    add("\t\t\t);")
    add("\t\t\tpath = Monitor;")
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")

    for name, paths in GROUPS.items():
        add("\t\t%s /* %s */ = {" % (subgroup_ids[name], name))
        add("\t\t\tisa = PBXGroup;")
        add("\t\t\tchildren = (")
        for path in paths:
            add("\t\t\t\t%s /* %s */," % (file_refs[path], os.path.basename(path)))
        add("\t\t\t);")
        add("\t\t\tpath = %s;" % name)
        add("\t\t\tsourceTree = \"<group>\";")
        add("\t\t};")

    add("\t\t%s /* Products */ = {" % products_group)
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    add("\t\t\t\t%s /* Monitor.app */," % product_ref)
    add("\t\t\t);")
    add("\t\t\tname = Products;")
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")
    add("/* End PBXGroup section */")

    # ---- PBXNativeTarget ----
    add("")
    add("/* Begin PBXNativeTarget section */")
    add("\t\t%s /* Monitor */ = {" % target)
    add("\t\t\tisa = PBXNativeTarget;")
    add("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXNativeTarget \"Monitor\" */;"
        % config_list_target)
    add("\t\t\tbuildPhases = (")
    add("\t\t\t\t%s /* Sources */," % sources_phase)
    add("\t\t\t\t%s /* Frameworks */," % frameworks_phase)
    add("\t\t\t\t%s /* Resources */," % resources_phase)
    add("\t\t\t);")
    add("\t\t\tbuildRules = (")
    add("\t\t\t);")
    add("\t\t\tdependencies = (")
    add("\t\t\t);")
    add("\t\t\tname = Monitor;")
    add("\t\t\tproductName = Monitor;")
    add("\t\t\tproductReference = %s /* Monitor.app */;" % product_ref)
    add("\t\t\tproductType = \"com.apple.product-type.application\";")
    add("\t\t};")
    add("/* End PBXNativeTarget section */")

    # ---- PBXProject ----
    add("")
    add("/* Begin PBXProject section */")
    add("\t\t%s /* Project object */ = {" % project)
    add("\t\t\tisa = PBXProject;")
    add("\t\t\tattributes = {")
    add("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    add("\t\t\t\tLastSwiftUpdateCheck = 1500;")
    add("\t\t\t\tLastUpgradeCheck = 1500;")
    add("\t\t\t\tTargetAttributes = {")
    add("\t\t\t\t\t%s = {" % target)
    add("\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;")
    add("\t\t\t\t\t};")
    add("\t\t\t\t};")
    add("\t\t\t};")
    add("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXProject \"Monitor\" */;"
        % config_list_project)
    add("\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
    add("\t\t\tdevelopmentRegion = \"zh-Hans\";")
    add("\t\t\thasScannedForEncodings = 0;")
    add("\t\t\tknownRegions = (")
    add("\t\t\t\t\"zh-Hans\",")
    add("\t\t\t\ten,")
    add("\t\t\t\tBase,")
    add("\t\t\t);")
    add("\t\t\tmainGroup = %s;" % main_group)
    add("\t\t\tproductRefGroup = %s /* Products */;" % products_group)
    add("\t\t\tprojectDirPath = \"\";")
    add("\t\t\tprojectRoot = \"\";")
    add("\t\t\ttargets = (")
    add("\t\t\t\t%s /* Monitor */," % target)
    add("\t\t\t);")
    add("\t\t};")
    add("/* End PBXProject section */")

    # ---- PBXResourcesBuildPhase ----
    add("")
    add("/* Begin PBXResourcesBuildPhase section */")
    add("\t\t%s /* Resources */ = {" % resources_phase)
    add("\t\t\tisa = PBXResourcesBuildPhase;")
    add("\t\t\tbuildActionMask = 2147483647;")
    add("\t\t\tfiles = (")
    for path in RESOURCES:
        add("\t\t\t\t%s /* %s in Resources */," % (res_build[path], os.path.basename(path)))
    add("\t\t\t);")
    add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    add("\t\t};")
    add("/* End PBXResourcesBuildPhase section */")

    # ---- PBXSourcesBuildPhase ----
    add("")
    add("/* Begin PBXSourcesBuildPhase section */")
    add("\t\t%s /* Sources */ = {" % sources_phase)
    add("\t\t\tisa = PBXSourcesBuildPhase;")
    add("\t\t\tbuildActionMask = 2147483647;")
    add("\t\t\tfiles = (")
    for path in SOURCES:
        add("\t\t\t\t%s /* %s in Sources */," % (build_files[path], os.path.basename(path)))
    add("\t\t\t);")
    add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    add("\t\t};")
    add("/* End PBXSourcesBuildPhase section */")

    # ---- XCBuildConfiguration ----
    shared_target = [
        ("ASSETCATALOG_COMPILER_APPICON_NAME", "AppIcon"),
        ("ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME", "AccentColor"),
        ("CODE_SIGN_ENTITLEMENTS", "Monitor/Monitor.entitlements"),
        ("CODE_SIGN_STYLE", "Automatic"),
        ("CURRENT_PROJECT_VERSION", "1"),
        ("DEVELOPMENT_ASSET_PATHS", '""'),
        ("ENABLE_PREVIEWS", "YES"),
        ("GENERATE_INFOPLIST_FILE", "NO"),
        ("INFOPLIST_FILE", "Monitor/Info.plist"),
        ("IPHONEOS_DEPLOYMENT_TARGET", DEPLOYMENT_TARGET),
        ("LD_RUNPATH_SEARCH_PATHS", '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"@executable_path/Frameworks",\n\t\t\t\t)'),
        ("MARKETING_VERSION", "5.0"),
        ("PRODUCT_BUNDLE_IDENTIFIER", BUNDLE_ID),
        ("PRODUCT_NAME", '"$(TARGET_NAME)"'),
        ("SUPPORTED_PLATFORMS", '"iphoneos iphonesimulator"'),
        ("SUPPORTS_MACCATALYST", "NO"),
        ("SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD", "NO"),
        ("SWIFT_EMIT_LOC_STRINGS", "YES"),
        ("SWIFT_STRICT_CONCURRENCY", "minimal"),
        ("SWIFT_VERSION", SWIFT_VERSION),
        ("TARGETED_DEVICE_FAMILY", '"1,2"'),
    ]

    add("")
    add("/* Begin XCBuildConfiguration section */")

    def emit_config(cfg_id, name, extra, include_target=True):
        add("\t\t%s /* %s */ = {" % (cfg_id, name))
        add("\t\t\tisa = XCBuildConfiguration;")
        add("\t\t\tbuildSettings = {")
        settings = []
        settings.extend(SHARED_SETTINGS)
        if include_target:
            settings.extend(shared_target)
        settings.extend(extra)
        for key, value in settings:
            add("\t\t\t\t%s = %s;" % (key, value))
        add("\t\t\t};")
        add("\t\t\tname = %s;" % name)
        add("\t\t};")

    emit_config(cfg_proj_debug, "Debug", PROJECT_DEBUG, include_target=False)
    emit_config(cfg_proj_release, "Release", PROJECT_RELEASE, include_target=False)
    emit_config(cfg_tgt_debug, "Debug", TARGET_DEBUG)
    emit_config(cfg_tgt_release, "Release", TARGET_RELEASE)
    add("/* End XCBuildConfiguration section */")

    # ---- XCConfigurationList ----
    add("")
    add("/* Begin XCConfigurationList section */")
    add("\t\t%s /* Build configuration list for PBXProject \"Monitor\" */ = {" % config_list_project)
    add("\t\t\tisa = XCConfigurationList;")
    add("\t\t\tbuildConfigurations = (")
    add("\t\t\t\t%s /* Debug */," % cfg_proj_debug)
    add("\t\t\t\t%s /* Release */," % cfg_proj_release)
    add("\t\t\t);")
    add("\t\t\tdefaultConfigurationIsVisible = 0;")
    add("\t\t\tdefaultConfigurationName = Release;")
    add("\t\t};")
    add("\t\t%s /* Build configuration list for PBXNativeTarget \"Monitor\" */ = {" % config_list_target)
    add("\t\t\tisa = XCConfigurationList;")
    add("\t\t\tbuildConfigurations = (")
    add("\t\t\t\t%s /* Debug */," % cfg_tgt_debug)
    add("\t\t\t\t%s /* Release */," % cfg_tgt_release)
    add("\t\t\t);")
    add("\t\t\tdefaultConfigurationIsVisible = 0;")
    add("\t\t\tdefaultConfigurationName = Release;")
    add("\t\t};")
    add("/* End XCConfigurationList section */")

    add("\t};")
    add("\trootObject = %s /* Project object */;" % project)
    add("}")
    add("")
    return "\n".join(lines)


SHARED_SETTINGS = [
    ("ALWAYS_SEARCH_USER_PATHS", "NO"),
    ("CLANG_ANALYZER_NONNULL", "YES"),
    ("CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION", "YES_AGGRESSIVE"),
    ("CLANG_ENABLE_MODULES", "YES"),
    ("CLANG_ENABLE_OBJC_ARC", "YES"),
    ("CLANG_ENABLE_OBJC_WEAK", "YES"),
    ("CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING", "YES"),
    ("CLANG_WARN_BOOL_CONVERSION", "YES"),
    ("CLANG_WARN_COMMA", "YES"),
    ("CLANG_WARN_CONSTANT_CONVERSION", "YES"),
    ("CLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS", "YES"),
    ("CLANG_WARN_DIRECT_OBJC_ISA_USAGE", "YES_ERROR"),
    ("CLANG_WARN_DOCUMENTATION_COMMENTS", "YES"),
    ("CLANG_WARN_EMPTY_BODY", "YES"),
    ("CLANG_WARN_ENUM_CONVERSION", "YES"),
    ("CLANG_WARN_INFINITE_RECURSION", "YES"),
    ("CLANG_WARN_INT_CONVERSION", "YES"),
    ("CLANG_WARN_NON_LITERAL_NULL_CONVERSION", "YES"),
    ("CLANG_WARN_OBJC_IMPLICIT_RETAIN_SELF", "YES"),
    ("CLANG_WARN_OBJC_LITERAL_CONVERSION", "YES"),
    ("CLANG_WARN_OBJC_ROOT_CLASS", "YES_ERROR"),
    ("CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER", "YES"),
    ("CLANG_WARN_RANGE_LOOP_ANALYSIS", "YES"),
    ("CLANG_WARN_STRICT_PROTOTYPES", "YES"),
    ("CLANG_WARN_SUSPICIOUS_MOVE", "YES"),
    ("CLANG_WARN_UNGUARDED_AVAILABILITY", "YES_AGGRESSIVE"),
    ("CLANG_WARN_UNREACHABLE_CODE", "YES"),
    ("CLANG_WARN__DUPLICATE_METHOD_MATCH", "YES"),
    ("COPY_PHASE_STRIP", "NO"),
    ("ENABLE_STRICT_OBJC_MSGSEND", "YES"),
    ("GCC_C_LANGUAGE_STANDARD", "gnu17"),
    ("GCC_NO_COMMON_BLOCKS", "YES"),
    ("GCC_WARN_64_TO_32_BIT_CONVERSION", "YES"),
    ("GCC_WARN_ABOUT_RETURN_TYPE", "YES_ERROR"),
    ("GCC_WARN_UNDECLARED_SELECTOR", "YES"),
    ("GCC_WARN_UNINITIALIZED_AUTOS", "YES_AGGRESSIVE"),
    ("GCC_WARN_UNUSED_FUNCTION", "YES"),
    ("GCC_WARN_UNUSED_VARIABLE", "YES"),
    ("LOCALIZATION_PREFERS_STRING_CATALOGS", "YES"),
    ("MTL_FAST_MATH", "YES"),
    ("SDKROOT", "iphoneos"),
]

PROJECT_DEBUG = [
    ("DEBUG_INFORMATION_FORMAT", "dwarf"),
    ("ENABLE_TESTABILITY", "YES"),
    ("GCC_DYNAMIC_NO_PIC", "NO"),
    ("GCC_OPTIMIZATION_LEVEL", "0"),
    ("GCC_PREPROCESSOR_DEFINITIONS", '(\n\t\t\t\t\t"DEBUG=1",\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t)'),
    ("MTL_ENABLE_DEBUG_INFO", "INCLUDE_SOURCE"),
    ("ONLY_ACTIVE_ARCH", "YES"),
    ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", '"DEBUG $(inherited)"'),
    ("SWIFT_OPTIMIZATION_LEVEL", '"-Onone"'),
]

PROJECT_RELEASE = [
    ("DEBUG_INFORMATION_FORMAT", '"dwarf-with-dsym"'),
    ("ENABLE_NS_ASSERTIONS", "NO"),
    ("MTL_ENABLE_DEBUG_INFO", "NO"),
    ("SWIFT_COMPILATION_MODE", "wholemodule"),
    ("SWIFT_OPTIMIZATION_LEVEL", '"-O"'),
    ("VALIDATE_PRODUCT", "YES"),
]

TARGET_DEBUG = []
TARGET_RELEASE = []


def main():
    content = build()
    out_dir = os.path.join(ROOT, "Monitor.xcodeproj")
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, "project.pbxproj")
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(content)
    print("wrote %s (%d bytes, %d objects)" % (path, len(content), len(_used)))


if __name__ == "__main__":
    main()
