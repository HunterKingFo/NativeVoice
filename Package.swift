// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "NativeVoice",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "NativeVoice", targets: ["NativeVoice"])],
    targets: [.executableTarget(name: "NativeVoice")],
    swiftLanguageModes: [.v5]
)
