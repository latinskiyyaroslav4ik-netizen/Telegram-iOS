load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# Dev-only Stars / collectible gift UI sandbox.
# Deliberately depends on nothing Telegram: no TelegramCore, Postbox, AccountContext.
# Bazel won't let this module import account, balance or transaction code even by accident.
swift_library(
    name = "StarsGiftPreviewUI",
    module_name = "StarsGiftPreviewUI",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    deps = [],
    visibility = [
        "//submodules/DebugSettingsUI:__pkg__",
        "//submodules/TelegramUI:__pkg__",
    ],
)
