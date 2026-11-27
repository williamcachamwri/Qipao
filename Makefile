.PHONY: project build test run clean

project:
	xcodegen generate

build: project
	xcodebuild -project QishuiMac.xcodeproj -scheme QishuiMac -configuration Debug -destination 'platform=macOS,arch=arm64' build

test:
	cd Packages/TelegramDesignSystem && swift test
	cd Packages/Support && swift test
	cd Packages/QishuiCore && swift test

clean:
	rm -rf QishuiMac.xcodeproj build DerivedData
