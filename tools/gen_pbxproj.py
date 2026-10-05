#!/usr/bin/env python3
"""Regenerate Circle.xcodeproj/project.pbxproj in clean Xcode 16 format (objectVersion 77)."""
import hashlib, os, uuid

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'Circle')

def nid(seed=None):
    if seed is not None:
        return hashlib.md5(seed.encode()).hexdigest()[:24].upper()
    return uuid.uuid4().hex[:24].upper()

# ---- collect sources ----
swift_files = []  # (relpath, group)
groups = {}       # groupname -> [relpaths]
for dirpath, dirnames, filenames in os.walk(SRC):
    dirnames.sort()
    for fn in sorted(filenames):
        if fn.endswith('.swift'):
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, SRC)
            d = os.path.dirname(rel)
            grp = d if d else '.'  # Models/X.swift -> Models, X.swift -> .
            swift_files.append((rel, grp))

print(f'{len(swift_files)} swift files')

# ---- ids (deterministic: same input -> same ids, so shared schemes stay valid) ----
ids = {}
def getid(name):
    if name not in ids:
        ids[name] = nid('circle-pbxproj-v1:' + name)
    return ids[name]

MAIN_GROUP = getid('maingroup')
APP_GROUP = getid('appgroup')
PRODUCTS_GROUP = getid('productsgroup')
PROJECT = getid('project')
TARGET = getid('target')
SOURCES_PHASE = getid('sourcesphase')
FRAMEWORKS_PHASE = getid('frameworksphase')
RESOURCES_PHASE = getid('resourcesphase')
APP_REF = getid('appref')
PROJ_CFG_LIST = getid('projcfglist')
TGT_CFG_LIST = getid('tgtcfglist')
PROJ_DEBUG = getid('projdebug')
PROJ_RELEASE = getid('projrelease')
TGT_DEBUG = getid('tgtdebug')
TGT_RELEASE = getid('tgtrelease')

fileref = {}
buildfile = {}
for rel, grp in swift_files:
    fileref[rel] = getid('fr:' + rel)
    buildfile[rel] = getid('bf:' + rel)
ASSETS = 'Assets.xcassets'
PREVIEW_ASSETS = os.path.join('Preview Content', 'Preview Assets.xcassets')
INFOPLIST = 'Info.plist'
ENTITLEMENTS = 'Circle.entitlements'
fileref[ASSETS] = getid('fr:assets')
fileref[PREVIEW_ASSETS] = getid('fr:previewassets')
fileref[INFOPLIST] = getid('fr:infoplist')
fileref[ENTITLEMENTS] = getid('fr:entitlements')
buildfile[ASSETS] = getid('bf:assets')
buildfile[PREVIEW_ASSETS] = getid('bf:previewassets')

# group ids for subfolders
subgroups = sorted(set(g for _, g in swift_files if g != '.'))
groupid = {g: getid('grp:' + g) for g in subgroups}
groupid['Preview Content'] = getid('grp:previewcontent')

out = []
W = out.append
W('// !$*UTF8*$!')
W('{')
W('\tarchiveVersion = 1;')
W('\tclasses = {')
W('\t};')
W('\tobjectVersion = 77;')
W('\tobjects = {')
W('')

# PBXBuildFile
W('/* Begin PBXBuildFile section */')
for rel, grp in swift_files:
    name = os.path.basename(rel)
    W(f'\t\t{buildfile[rel]} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fileref[rel]} /* {name} */; }};')
W(f'\t\t{buildfile[ASSETS]} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {fileref[ASSETS]} /* Assets.xcassets */; }};')
W(f'\t\t{buildfile[PREVIEW_ASSETS]} /* Preview Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {fileref[PREVIEW_ASSETS]} /* Preview Assets.xcassets */; }};')
W('/* End PBXBuildFile section */')
W('')

# PBXFileReference
W('/* Begin PBXFileReference section */')
W(f'\t\t{APP_REF} /* Circle.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Circle.app; sourceTree = BUILT_PRODUCTS_DIR; }};')
for rel, grp in swift_files:
    name = os.path.basename(rel)
    # path is relative to the immediate parent group, so basename only
    W(f'\t\t{fileref[rel]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{name}"; sourceTree = "<group>"; }};')
W(f'\t\t{fileref[ASSETS]} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; }};')
W(f'\t\t{fileref[PREVIEW_ASSETS]} /* Preview Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = "Preview Assets.xcassets"; sourceTree = "<group>"; }};')
W(f'\t\t{fileref[INFOPLIST]} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};')
W(f'\t\t{fileref[ENTITLEMENTS]} /* Circle.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = Circle.entitlements; sourceTree = "<group>"; }};')
W('/* End PBXFileReference section */')
W('')

# PBXFrameworksBuildPhase
W('/* Begin PBXFrameworksBuildPhase section */')
W(f'\t\t{FRAMEWORKS_PHASE} /* Frameworks */ = {{')
W('\t\t\tisa = PBXFrameworksBuildPhase;')
W('\t\t\tbuildActionMask = 2147483647;')
W('\t\t\tfiles = (')
W('\t\t\t);')
W('\t\t\trunOnlyForDeploymentPostprocessing = 0;')
W('\t\t};')
W('/* End PBXFrameworksBuildPhase section */')
W('')

# PBXGroup
W('/* Begin PBXGroup section */')
def grp_block(gid, children, name=None, path=None):
    W(f'\t\t{gid} = {{')
    W('\t\t\tisa = PBXGroup;')
    W('\t\t\tchildren = (')
    for cid, cname in children:
        W(f'\t\t\t\t{cid} /* {cname} */,')
    W('\t\t\t);')
    if name: W(f'\t\t\tname = {name};')
    if path: W(f'\t\t\tpath = {path};')
    W('\t\t\tsourceTree = "<group>";')
    W('\t\t};')
# main
grp_block(MAIN_GROUP, [(APP_GROUP, 'Circle'), (PRODUCTS_GROUP, 'Products')], name='Circle')
# products
grp_block(PRODUCTS_GROUP, [(APP_REF, 'Circle.app')], name='Products')
# app folder children
app_children = []
top_swift = [(fileref[r], os.path.basename(r)) for r, g in swift_files if g == '.']
for cid, cname in sorted(top_swift, key=lambda x: x[1]):
    app_children.append((cid, cname))
app_children.append((fileref[ASSETS], 'Assets.xcassets'))
app_children.append((groupid['Preview Content'], 'Preview Content'))
for g in sorted(subgroups):
    if os.sep not in g:  # top-level only; nested groups hang under their parent
        app_children.append((groupid[g], g))
app_children.append((fileref[INFOPLIST], 'Info.plist'))
app_children.append((fileref[ENTITLEMENTS], 'Circle.entitlements'))
grp_block(APP_GROUP, app_children, path='Circle')
# preview content
grp_block(groupid['Preview Content'], [(fileref[PREVIEW_ASSETS], 'Preview Assets.xcassets')], path='"Preview Content"')
# subgroups (nested, e.g. Views/Chat)
def ensure_parents():
    pass
for g in sorted(subgroups):
    parts = g.split(os.sep)
    kids = [(fileref[r], os.path.basename(r)) for r, gg in swift_files if gg == g]
    kids.sort(key=lambda x: x[1])
    # nested subgroups of g
    for g2 in sorted(subgroups):
        if g2.startswith(g + os.sep) and os.sep not in g2[len(g)+1:]:
            kids.append((groupid[g2], g2.split(os.sep)[-1]))
    grp_block(groupid[g], kids, path=f'"{parts[-1]}"')
W('/* End PBXGroup section */')
W('')

# PBXNativeTarget
W('/* Begin PBXNativeTarget section */')
W(f'\t\t{TARGET} /* Circle */ = {{')
W('\t\t\tisa = PBXNativeTarget;')
W(f'\t\t\tbuildConfigurationList = {TGT_CFG_LIST} /* Build configuration list for PBXNativeTarget "Circle" */;')
W('\t\t\tbuildPhases = (')
W(f'\t\t\t\t{SOURCES_PHASE} /* Sources */,')
W(f'\t\t\t\t{FRAMEWORKS_PHASE} /* Frameworks */,')
W(f'\t\t\t\t{RESOURCES_PHASE} /* Resources */,')
W('\t\t\t);')
W('\t\t\tbuildRules = (')
W('\t\t\t);')
W('\t\t\tdependencies = (')
W('\t\t\t);')
W('\t\t\tname = Circle;')
W('\t\t\tpackageProductDependencies = (')
W('\t\t\t);')
W('\t\t\tproductName = Circle;')
W(f'\t\t\tproductReference = {APP_REF} /* Circle.app */;')
W('\t\t\tproductType = "com.apple.product-type.application";')
W('\t\t\tSystemCapabilities = {')
W('\t\t\t\tcom.apple.iCloud = {')
W('\t\t\t\t\tenabled = 1;')
W('\t\t\t\t};')
W('\t\t\t};')
W('\t};')
W('/* End PBXNativeTarget section */')
W('')

# PBXProject
W('/* Begin PBXProject section */')
W(f'\t\t{PROJECT} /* Project object */ = {{')
W('\t\t\tisa = PBXProject;')
W('\t\t\tattributes = {')
W('\t\t\t\tBuildIndependentTargetsInParallel = 1;')
W('\t\t\t\tLastSwiftUpdateCheck = 1600;')
W('\t\t\t\tLastUpgradeCheck = 1640;')
W('\t\t\t\tTargetAttributes = {')
W(f'\t\t\t\t\t{TARGET} = {{')
W('\t\t\t\t\t\tCreatedOnToolsVersion = 16.4;')
W('\t\t\t\t\t};')
W('\t\t\t\t};')
W('\t\t\t};')
W(f'\t\t\tbuildConfigurationList = {PROJ_CFG_LIST} /* Build configuration list for PBXProject "Circle" */;')
W('\t\t\tcompatibilityVersion = "Xcode 16.0";')
W('\t\t\tdevelopmentRegion = en;')
W('\t\t\thasScannedForEncodings = 0;')
W('\t\t\tknownRegions = (')
W('\t\t\t\ten,')
W('\t\t\t\tBase,')
W('\t\t\t);')
W(f'\t\t\tmainGroup = {MAIN_GROUP};')
W('\t\t\tminimizedProjectReferenceProxies = 1;')
W('\t\t\tpreferredProjectObjectVersion = 77;')
W(f'\t\t\tproductRefGroup = {PRODUCTS_GROUP} /* Products */;')
W('\t\t\tprojectDirPath = "";')
W('\t\t\tprojectRoot = "";')
W('\t\t\ttargets = (')
W(f'\t\t\t\t{TARGET} /* Circle */,')
W('\t\t\t);')
W('\t\t};')
W('/* End PBXProject section */')
W('')

# PBXResourcesBuildPhase
W('/* Begin PBXResourcesBuildPhase section */')
W(f'\t\t{RESOURCES_PHASE} /* Resources */ = {{')
W('\t\t\tisa = PBXResourcesBuildPhase;')
W('\t\t\tbuildActionMask = 2147483647;')
W('\t\t\tfiles = (')
W(f'\t\t\t\t{buildfile[PREVIEW_ASSETS]} /* Preview Assets.xcassets in Resources */,')
W(f'\t\t\t\t{buildfile[ASSETS]} /* Assets.xcassets in Resources */,')
W('\t\t\t);')
W('\t\t\trunOnlyForDeploymentPostprocessing = 0;')
W('\t\t};')
W('/* End PBXResourcesBuildPhase section */')
W('')

# PBXSourcesBuildPhase
W('/* Begin PBXSourcesBuildPhase section */')
W(f'\t\t{SOURCES_PHASE} /* Sources */ = {{')
W('\t\t\tisa = PBXSourcesBuildPhase;')
W('\t\t\tbuildActionMask = 2147483647;')
W('\t\t\tfiles = (')
for rel, grp in swift_files:
    name = os.path.basename(rel)
    W(f'\t\t\t\t{buildfile[rel]} /* {name} in Sources */,')
W('\t\t\t);')
W('\t\t\trunOnlyForDeploymentPostprocessing = 0;')
W('\t\t};')
W('/* End PBXSourcesBuildPhase section */')
W('')

# XCBuildConfiguration
def cfg_block(cid, name, settings):
    W(f'\t\t{cid} /* {name} */ = {{')
    W('\t\t\tisa = XCBuildConfiguration;')
    W('\t\t\tbuildSettings = {')
    for k, v in settings:
        W(f'\t\t\t\t{k} = {v};')
    W('\t\t\t};')
    W(f'\t\t\tname = {name};')
    W('\t\t};')

W('/* Begin XCBuildConfiguration section */')
proj_debug = [
    ('ALWAYS_SEARCH_USER_PATHS', 'NO'),
    ('CLANG_ANALYZER_NONNULL', 'YES'),
    ('CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION', 'YES_AGGRESSIVE'),
    ('CLANG_CXX_LANGUAGE_STANDARD', '"gnu++20"'),
    ('CLANG_ENABLE_MODULES', 'YES'),
    ('CLANG_ENABLE_OBJC_ARC', 'YES'),
    ('CLANG_ENABLE_OBJC_WEAK', 'YES'),
    ('CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING', 'YES'),
    ('CLANG_WARN_BOOL_CONVERSION', 'YES'),
    ('CLANG_WARN_COMMA', 'YES'),
    ('CLANG_WARN_CONSTANT_CONVERSION', 'YES'),
    ('CLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS', 'YES'),
    ('CLANG_WARN_DIRECT_OBJC_ISA_USAGE', 'YES_ERROR'),
    ('CLANG_WARN_DOCUMENTATION_COMMENTS', 'YES'),
    ('CLANG_WARN_EMPTY_BODY', 'YES'),
    ('CLANG_WARN_ENUM_CONVERSION', 'YES'),
    ('CLANG_WARN_INFINITE_RECURSION', 'YES'),
    ('CLANG_WARN_INT_CONVERSION', 'YES'),
    ('CLANG_WARN_NON_LITERAL_NULL_CONVERSION', 'YES'),
    ('CLANG_WARN_OBJC_LITERAL_CONVERSION', 'YES'),
    ('CLANG_WARN_OBJC_ROOT_CLASS', 'YES_ERROR'),
    ('CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER', 'YES'),
    ('CLANG_WARN_RANGE_LOOP_ANALYSIS', 'YES'),
    ('CLANG_WARN_STRICT_PROTOTYPES', 'YES'),
    ('CLANG_WARN_SUSPICIOUS_MOVE', 'YES'),
    ('CLANG_WARN_UNGUARDED_AVAILABILITY', 'YES_AGGRESSIVE'),
    ('CLANG_WARN_UNREACHABLE_CODE', 'YES'),
    ('CLANG_WARN__DUPLICATE_METHOD_MATCH', 'YES'),
    ('COPY_PHASE_STRIP', 'NO'),
    ('DEBUG_INFORMATION_FORMAT', 'dwarf'),
    ('ENABLE_STRICT_OBJC_MSGSEND', 'YES'),
    ('ENABLE_TESTABILITY', 'YES'),
    ('GCC_C_LANGUAGE_STANDARD', 'gnu17'),
    ('GCC_DYNAMIC_NO_PIC', 'NO'),
    ('GCC_NO_COMMON_BLOCKS', 'YES'),
    ('GCC_OPTIMIZATION_LEVEL', '0'),
    ('GCC_PREPROCESSOR_DEFINITIONS', '("DEBUG=1", "$(inherited)")'),
    ('GCC_WARN_64_TO_32_BIT_CONVERSION', 'YES'),
    ('GCC_WARN_ABOUT_RETURN_TYPE', 'YES_ERROR'),
    ('GCC_WARN_UNDECLARED_SELECTOR', 'YES'),
    ('GCC_WARN_UNINITIALIZED_AUTOS', 'YES_AGGRESSIVE'),
    ('GCC_WARN_UNUSED_FUNCTION', 'YES'),
    ('GCC_WARN_UNUSED_VARIABLE', 'YES'),
    ('MTL_ENABLE_DEBUG_INFO', 'INCLUDE_SOURCE'),
    ('MTL_FAST_MATH', 'YES'),
    ('ONLY_ACTIVE_ARCH', 'YES'),
    ('SDKROOT', 'iphoneos'),
]
proj_release = [s for s in proj_debug if s[0] not in ('ENABLE_TESTABILITY', 'GCC_PREPROCESSOR_DEFINITIONS', 'MTL_ENABLE_DEBUG_INFO', 'ONLY_ACTIVE_ARCH')]
proj_release = [(k, v) for k, v in proj_release]
# adjust release specifics
def rel_settings(base):
    out = []
    for k, v in base:
        if k == 'COPY_PHASE_STRIP': v = 'NO'
        if k == 'DEBUG_INFORMATION_FORMAT': v = '"dwarf-with-dsym"'
        if k == 'ENABLE_NS_ASSERTIONS': v = 'NO'
        if k == 'GCC_OPTIMIZATION_LEVEL': v = '0'
        if k == 'MTL_ENABLE_DEBUG_INFO': v = 'NO'
        out.append((k, v))
    out.append(('ENABLE_NS_ASSERTIONS', 'NO'))
    return out

cfg_block(PROJ_DEBUG, 'Debug', proj_debug)
cfg_block(PROJ_RELEASE, 'Release', rel_settings(proj_release))

tgt_base = [
    ('ASSETCATALOG_COMPILER_APPICON_NAME', 'AppIcon'),
    ('ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS', 'YES'),
    ('ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME', 'AccentColor'),
    ('CODE_SIGN_STYLE', 'Automatic'),
    ('CODE_SIGN_ENTITLEMENTS', '"$(SRCROOT)/Circle/Circle.entitlements"'),
    ('CURRENT_PROJECT_VERSION', '1'),
    ('DEVELOPMENT_TEAM', '""'),
    ('ENABLE_PREVIEWS', 'YES'),
    ('GENERATE_INFOPLIST_FILE', 'NO'),
    ('INFOPLIST_FILE', '"$(SRCROOT)/Circle/Info.plist"'),
    ('INFOPLIST_KEY_CFBundleDisplayName', 'Circle'),
    ('INFOPLIST_KEY_LSApplicationCategoryType', '"public.app-category.social-networking"'),
    ('INFOPLIST_KEY_UIApplicationSceneManifest_Generation', 'YES'),
    ('INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents', 'YES'),
    ('IPHONEOS_DEPLOYMENT_TARGET', '17.0'),
    ('LD_RUNPATH_SEARCH_PATHS', '("$(inherited)", "@executable_path/Frameworks")'),
    ('MARKETING_VERSION', '1.0'),
    ('PRODUCT_BUNDLE_IDENTIFIER', 'com.banorinc.circle'),
    ('PRODUCT_NAME', '"$(TARGET_NAME)"'),
    ('SWIFT_EMIT_LOC_STRINGS', 'YES'),
    ('SWIFT_VERSION', '5.0'),
    ('TARGETED_DEVICE_FAMILY', '"1,2"'),
]
tgt_debug = tgt_base + [('SWIFT_ACTIVE_COMPILATION_CONDITIONS', 'DEBUG'), ('SWIFT_OPTIMIZATION_LEVEL', '"-Onone"')]
tgt_release = tgt_base + [('SWIFT_OPTIMIZATION_LEVEL', '"-O"')]
cfg_block(TGT_DEBUG, 'Debug', tgt_debug)
cfg_block(TGT_RELEASE, 'Release', tgt_release)
W('/* End XCBuildConfiguration section */')
W('')

# XCConfigurationList
W('/* Begin XCConfigurationList section */')
for lid, cfgname, d, r in [(PROJ_CFG_LIST, 'PBXProject "Circle"', PROJ_DEBUG, PROJ_RELEASE),
                            (TGT_CFG_LIST, 'PBXNativeTarget "Circle"', TGT_DEBUG, TGT_RELEASE)]:
    W(f'\t\t{lid} /* Build configuration list for {cfgname} */ = {{')
    W('\t\t\tisa = XCConfigurationList;')
    W('\t\t\tbuildConfigurations = (')
    W(f'\t\t\t\t{d} /* Debug */,')
    W(f'\t\t\t\t{r} /* Release */,')
    W('\t\t\t);')
    W('\t\t\tdefaultConfigurationIsVisible = 0;')
    W('\t\t\tdefaultConfigurationName = Release;')
    W('\t\t};')
W('/* End XCConfigurationList section */')
W('\t};')
W(f'\trootObject = {PROJECT} /* Project object */;')
W('}')

path = os.path.join(ROOT, 'Circle.xcodeproj', 'project.pbxproj')
with open(path, 'w') as f:
    f.write('\n'.join(out))
print('wrote', path)
