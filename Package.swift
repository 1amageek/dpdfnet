// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DPDFNet",
    platforms: [.macOS(.v14)],
    products: [.library(name: "DPDFNet", targets: ["DPDFNet"])],
    dependencies: [
        .package(url: "https://github.com/seamsai/onnxruntime-swift-package-manager.git",
                 revision: "01a995342900e7b399fa600ce4ef0d28cc471cbb")
    ],
    targets: [
        .target(name: "DPDFNet", dependencies: [
            .product(name: "onnxruntime", package: "onnxruntime-swift-package-manager")
        ], resources: [.copy("Resources/DPDFNet")]),
        .testTarget(name: "DPDFNetTests", dependencies: ["DPDFNet"], resources: [.copy("Fixtures")])
    ]
)
