load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# Startup diagnostics + app-group fallback for re-signed (sideloaded) builds.
# Foundation/Security only: no TelegramCore, Postbox or AccountContext.
swift_library(
    name = "SideloadDiagnostics",
    module_name = "SideloadDiagnostics",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    deps = [],
    visibility = [
        "//submodules/TelegramUI:__pkg__",
    ],
)
