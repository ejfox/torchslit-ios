#!/bin/bash
# Setup script for Torchslit iOS project
# Run this on a Mac with Xcode installed

set -e

echo "Setting up Torchslit Xcode project..."

# Check for Xcode
if ! command -v xcodebuild &> /dev/null; then
    echo "Error: Xcode not found. Please install Xcode from the App Store."
    exit 1
fi

# Create Xcode project using swift package
cat > Package.swift << 'EOF'
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Torchslit",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "Torchslit", targets: ["Torchslit"])
    ],
    targets: [
        .target(
            name: "Torchslit",
            path: "Torchslit/Sources"
        )
    ]
)
EOF

echo "Package.swift created."
echo ""
echo "To create an Xcode project:"
echo "1. Open Xcode"
echo "2. File > New > Project"
echo "3. Choose iOS > App"
echo "4. Name: Torchslit, Interface: SwiftUI, Language: Swift"
echo "5. Copy the files from Torchslit/Sources/ into your new project"
echo "6. Add the Metal shader to your project"
echo "7. Update Info.plist with camera permissions"
echo ""
echo "Or use 'xcodegen' or 'tuist' for automated project generation."
