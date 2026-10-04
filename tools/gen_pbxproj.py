#!/usr/bin/env python3
"""Generate Circle.xcodeproj/project.pbxproj from the source tree.

Run from the repo root:  python3 tools/gen_pbxproj.py
Scans Circle/ for .swift files, .xcassets bundles, and Info.plist,
then emits a valid Xcode 16 project (iOS 17+, Swift 5).
IDs are deterministic hashes of paths so the file is stable across runs.
"""
import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_DIR = os.path.join(ROOT, "Circle")
APP_NAME = "Circle"


def uid(seed: str) -> str:
    return hashlib.sha256(seed.encode("utf-8")).hexdigest()[:24].upper()


def collect():
    """Return (swift_rel_paths, xcassets_rel_dirs)."""
    swift, xcassets = [], []
    for dirpath, dirnames, filenames in os.walk(APP_DIR):
        # .xcassets contents are managed by Xcode; reference the bundle only.
        if dirpath.endswith(".xcassets"):
            rel = os.path.relpath(dirpath, APP_DIR)
            xcassets.append(rel)
            dirnames[:] = []
            continue
        for fn in sorted(filenames):
            if fn == ".DS_Store":
                continue
            if fn.endswith(".swift"):
                swift.append(os.path.relpath(os.path.join(dirpath, fn), APP_DIR))
    return sorted(swift), sorted(xcassets)


def build_group_tree(paths):
    """Nested dict tree of directories -> {'files': [...], 'dirs': {...}}."""
    root = {"files": [], "dirs": {}}
    for rel in paths:
        parts = rel.split(os.sep)
        node = root
        for part in parts[:-1]:
            node = node["dirs"].setdefault(part, {"files": [], "dirs": {}})
        node["files"].append(parts[-1])
    return root


def main():
    swift_files, xcassets_dirs = collect()
    has_info_plist = os.path.exists(os.path.join(APP_DIR, "Info.plist"))

    build_files, file_refs = [], []
    group_sections = []
    group_ids = {}

    def group_id(rel):
        return uid("group:" + rel)

    def emit_groups(tree, rel):
        """Recursively emit PBXGroup entries. Returns list of child ids."""
        children = []
        for d in sorted(tree["dirs"]):
            child_rel = os.path.join(rel, d) if rel else d
            gid = group_id(child_rel)
            group_ids[child_rel] = gid
            sub_children = emit_groups(tree["dirs"][d], child_rel)
            group_sections.append(
                f"\t\t{gid} /* {d} */ = {{isa = PBXGroup; children = ("
                + "".join(f"\n\t\t\t{c}," for c in sub_children)
                + "\n\t\t); path = " + quote(d) + "; sourceTree = \"<group>\"; };"
            )
            children.append(f"{gid} /* {d} */")
        for f in sorted(tree["files"]):
            # files directly under Circle/ (CircleApp.swift, Info.plist)
            fr = uid("file:" + (os.path.join(rel, f) if rel else f))
            file_refs.append(
                file_entry(fr, f, "Info.plist" if f == "Info.plist" else None)
            )
            children.append(f"{fr} /* {f} */")
        return children

    def quote(s):
        return f'"{s}"' if " " in s else s

    def file_entry(fr, name, kind):
        if name.endswith(".swift"):
            t = "sourcecode.swift"
        elif name == "Info.plist":
            t = "text.plist.xml"
        else:
            t = "text"
        return (
            f"\t\t{fr} /* {name} */ = {{isa = PBXFileReference; "
            f"lastKnownFileType = {t}; path = {quote(name)}; sourceTree = \"<group>\"; }};"
        )

    # Top-level Circle group children: subgroups + loose files + xcassets.
    tree = build_group_tree(swift_files)
    top_children = emit_groups(tree, "")

    for rel in xcassets_dirs:
        # "Preview Content" is handled by the dedicated block below.
        if rel.startswith("Preview Content" + os.sep):
            continue
        name = os.path.basename(rel)
        fr = uid("file:" + rel)
        file_refs.append(
            f"\t\t{fr} /* {name} */ = {{isa = PBXFileReference; "
            f"lastKnownFileType = folder.assetcatalog; path = {quote(name)}; "
            f'sourceTree = "<group>"; }};'
        )
        top_children.append(f"{fr} /* {name} */")

    # "Preview Content" group (has a space -> quoted path)
    preview_rel = "Preview Content"
    preview_assets = os.path.join(APP_DIR, preview_rel, "Preview Assets.xcassets")
    if os.path.isdir(preview_assets):
        gid = group_id(preview_rel)
        fr = uid("file:" + preview_rel + "/Preview Assets.xcassets")
        file_refs.append(
            f"\t\t{fr} /* Preview Assets.xcassets */ = {{isa = PBXFileReference; "
            f'lastKnownFileType = folder.assetcatalog; path = "Preview Assets.xcassets"; '
            f'sourceTree = "<group>"; }};'
        )
        group_sections.append(
            f"\t\t{gid} /* Preview Content */ = {{isa = PBXGroup; children = (\n"
            f"\t\t\t{fr} /* Preview Assets.xcassets */,\n"
            f"\t\t); path = \"Preview Content\"; sourceTree = \"<group>\"; }};"
        )
        top_children.append(f"{gid} /* Preview Content */")
        # Note: collect() already found this bundle via os.walk, so it is
        # present in xcassets_dirs and will be added to the Resources phase.

    # Resource build files for every xcassets bundle found.
    resource_build, resource_ref_list = [], []
    for rel in xcassets_dirs:
        name = os.path.basename(rel)
        fr = uid("file:" + rel)
        # ensure a file ref exists (top-level ones were added above)
        bf = uid("build:resource:" + rel)
        resource_build.append(
            f"\t\t{bf} /* {name} in Resources */ = {{isa = PBXBuildFile; fileRef = {fr} /* {name} */; }};"
        )
        resource_ref_list.append(f"{bf} /* {name} in Resources */")

    # Source build files.
    source_build, source_ref_list = [], []
    for rel in swift_files:
        name = os.path.basename(rel)
        fr = uid("file:" + rel)
        bf = uid("build:source:" + rel)
        source_build.append(
            f"\t\t{bf} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fr} /* {name} */; }};"
        )
        source_ref_list.append(f"{bf} /* {name} in Sources */")

    # IDs
    project_id = uid("project")
    target_id = uid("target:" + APP_NAME)
    product_ref = uid("product:" + APP_NAME)
    main_group = uid("group:main")
    products_group = uid("group:products")
    circle_group = uid("group:Circle")
    sources_phase = uid("phase:sources")
    resources_phase = uid("phase:resources")
    frameworks_phase = uid("phase:frameworks")
    proj_cfg_list = uid("cfglist:project")
    tgt_cfg_list = uid("cfglist:target")
    proj_dbg = uid("config:project:debug")
    proj_rel = uid("config:project:release")
    tgt_dbg = uid("config:target:debug")
    tgt_rel = uid("config:target:release")

    def join(items):
        return "".join(f"\n\t\t\t{i}," for i in items)

    pbx = f"""// !$*UTF8*$!
{{
\tarchiveVersion = 1;
\tclasses = {{
\t}};
\tobjectVersion = 56;
\tobjects = {{

/* Begin PBXBuildFile section */
{chr(10).join(source_build)}
{chr(10).join(resource_build)}
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
{chr(10).join(file_refs)}
\t\t{product_ref} /* {APP_NAME}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {APP_NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; }};
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
\t\t{frameworks_phase} /* Frameworks */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
\t\t{main_group} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{circle_group} /* {APP_NAME} */,
\t\t\t\t{products_group} /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{circle_group} /* {APP_NAME} */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = ({join(top_children)}
\t\t\t);
\t\t\tpath = {APP_NAME};
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{products_group} /* Products */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{product_ref} /* {APP_NAME}.app */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};
{chr(10).join(group_sections)}
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
\t\t{target_id} /* {APP_NAME} */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {tgt_cfg_list} /* Build configuration list for PBXNativeTarget "{APP_NAME}" */;
\t\t\tbuildPhases = (
\t\t\t\t{sources_phase} /* Sources */,
\t\t\t\t{frameworks_phase} /* Frameworks */,
\t\t\t\t{resources_phase} /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = {APP_NAME};
\t\t\tproductName = {APP_NAME};
\t\t\tproductReference = {product_ref} /* {APP_NAME}.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
\t\t{project_id} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastUpgradeCheck = 1600;
\t\t\t\tTargetAttributes = {{
\t\t\t\t\t{target_id} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;
\t\t\t\t\t}};
\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {proj_cfg_list} /* Build configuration list for PBXProject "{APP_NAME}" */;
\t\t\tcompatibilityVersion = "Xcode 16.0";
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {main_group};
\t\t\tproductRefGroup = {products_group} /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{target_id} /* {APP_NAME} */,
\t\t\t);
\t\t}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
\t\t{resources_phase} /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = ({join(resource_ref_list)}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
\t\t{sources_phase} /* Sources */ = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = ({join(source_ref_list)}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
\t\t{proj_dbg} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ANALYZER_NONNULL = YES;
\t\t\t\tCLANG_CXX_LANGUAGE_STANDARD = "gnu++20";
\t\t\t\tCOPY_PHASE_STRIP = NO;
\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tENABLE_STRICT_OBJC_MSGSEND = YES;
\t\t\t\tGCC_C_LANGUAGE_STANDARD = gnu11;
\t\t\t\tMTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
\t\t\t\tMTL_FAST_MATH = YES;
\t\t\t\tONLY_ACTIVE_ARCH = YES;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{proj_rel} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ANALYZER_NONNULL = YES;
\t\t\t\tCLANG_CXX_LANGUAGE_STANDARD = "gnu++20";
\t\t\t\tCOPY_PHASE_STRIP = NO;
\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
\t\t\t\tENABLE_NS_ASSERTIONS = NO;
\t\t\t\tENABLE_STRICT_OBJC_MSGSEND = YES;
\t\t\t\tGCC_C_LANGUAGE_STANDARD = gnu11;
\t\t\t\tMTL_ENABLE_DEBUG_INFO = NO;
\t\t\t\tMTL_FAST_MATH = YES;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t}};
\t\t\tname = Release;
\t\t}};
\t\t{tgt_dbg} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEVELOPMENT_TEAM = "";
\t\t\t\tENABLE_PREVIEWS = YES;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = "$(SRCROOT)/{APP_NAME}/Info.plist";
\t\t\t\tINFOPLIST_KEY_CFBundleDisplayName = {APP_NAME};
\t\t\t\tINFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.social-networking";
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.banorinc.circle;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{tgt_rel} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEVELOPMENT_TEAM = "";
\t\t\t\tENABLE_PREVIEWS = YES;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = "$(SRCROOT)/{APP_NAME}/Info.plist";
\t\t\t\tINFOPLIST_KEY_CFBundleDisplayName = {APP_NAME};
\t\t\t\tINFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.social-networking";
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.banorinc.circle;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t}};
\t\t\tname = Release;
\t\t}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
\t\t{proj_cfg_list} /* Build configuration list for PBXProject "{APP_NAME}" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{proj_dbg} /* Debug */,
\t\t\t\t{proj_rel} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
\t\t{tgt_cfg_list} /* Build configuration list for PBXNativeTarget "{APP_NAME}" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{tgt_dbg} /* Debug */,
\t\t\t\t{tgt_rel} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
/* End XCConfigurationList section */
\t}};
\trootObject = {project_id} /* Project object */;
}}
"""

    out = os.path.join(ROOT, f"{APP_NAME}.xcodeproj", "project.pbxproj")
    with open(out, "w") as f:
        f.write(pbx)
    print(f"Wrote {out}")
    print(f"  {len(swift_files)} swift files, {len(xcassets_dirs)} asset catalogs")


if __name__ == "__main__":
    main()
