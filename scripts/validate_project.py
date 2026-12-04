#!/usr/bin/env python3
"""工程预检：不依赖 Xcode，验证 pbxproj / plist / scheme / 源码引用的一致性。

本地：python3 scripts/validate_project.py
CI  ：GitHub Actions 的 "Validate project structure" 步骤会调用它。
"""
import os
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PBX = os.path.join(ROOT, "XOrigImage.xcodeproj", "project.pbxproj")
SCHEME = os.path.join(ROOT, "XOrigImage.xcodeproj", "xcshareddata", "xcschemes", "XOrigImage.xcscheme")
MAIN_PLIST = os.path.join(ROOT, "XOrigImage", "Info.plist")
EXT_PLIST = os.path.join(ROOT, "ShareExtension", "Info.plist")

errors = []


def check(condition, message):
    if condition:
        print("  OK   " + message)
    else:
        print("  FAIL " + message)
        errors.append(message)


def main():
    if not os.path.exists(PBX):
        print("找不到 project.pbxproj")
        return 1

    pbx = open(PBX, encoding="utf-8").read()
    defs = set(re.findall(r"^\t\t([0-9A-F]{24}) .*?= \{", pbx, re.M))
    all_ids = set(re.findall(r"\b([0-9A-F]{24})\b", pbx))
    check(bool(defs) and not (all_ids - defs),
          "pbxproj 所有 UUID 引用都有定义（%d 个对象）" % len(defs))
    check(pbx.count("com.apple.product-type.application") == 1, "主 app target 存在")
    check(pbx.count("com.apple.product-type.app-extension") == 1, "Share Extension target 存在")
    check("PBXCopyFilesBuildPhase" in pbx and "dstSubfolderSpec = 13" in pbx,
          "Embed App Extensions 阶段存在")
    check("PBXTargetDependency" in pbx, "主 target 依赖扩展 target")
    check("VideoDownloader.swift in Sources" in pbx, "视频下载源码已加入编译")

    srcs = set(re.findall(r"([A-Za-z0-9_]+\.swift) in Sources", pbx))
    missing = [name for name in srcs
               if not os.path.exists(os.path.join(ROOT, "XOrigImage", name))
               and not os.path.exists(os.path.join(ROOT, "ShareExtension", name))]
    check(not missing, "Sources 阶段引用的源码都存在（%d 个）%s" %
          (len(srcs), "" if not missing else "，缺失：" + ", ".join(missing)))

    for path, required in [(MAIN_PLIST, "NSPhotoLibraryAddUsageDescription"),
                           (EXT_PLIST, "NSExtension")]:
        try:
            with open(path, "rb") as fh:
                data = plistlib.load(fh)
            check(required in data,
                  "%s 合法且含 %s" % (os.path.relpath(path, ROOT), required))
        except Exception as exc:
            check(False, "%s 解析失败：%s" % (os.path.relpath(path, ROOT), exc))

    check(os.path.exists(os.path.join(ROOT, "XOrigImage", "Assets.xcassets",
                                      "AppIcon.appiconset", "AppIcon-1024.png")),
          "AppIcon 1024x1024 资源存在")

    try:
        tree = ET.parse(SCHEME)
        refs = [node.get("BlueprintIdentifier") for node in tree.iter("BuildableReference")]
        check(len(refs) >= 2 and all(value in defs for value in refs),
              "shared scheme 的 BlueprintIdentifier 与工程一致")
    except Exception as exc:
        check(False, "xcscheme 解析失败：%s" % exc)

    print()
    if errors:
        print("预检失败：%d 项" % len(errors))
        return 1
    print("预检通过 ✅")
    return 0


if __name__ == "__main__":
    sys.exit(main())
