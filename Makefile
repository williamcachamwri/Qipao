.PHONY: project build release install test bump appcast clean

VERSION ?= patch

project:
	xcodegen generate

build: project
	xcodebuild -project QishuiMac.xcodeproj -scheme QishuiMac -configuration Debug -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO build

release: project
	xcodebuild -project QishuiMac.xcodeproj -scheme QishuiMac -configuration Release -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO build

install: release
	@APP_PATH="$$(xcodebuild -project QishuiMac.xcodeproj -scheme QishuiMac -configuration Release -destination 'platform=macOS,arch=arm64' -showBuildSettings | awk -F ' = ' '/TARGET_BUILD_DIR/ {print $$2; exit}')/气泡音.app"; \
	rm -rf "/Applications/气泡音.app"; \
	cp -R "$$APP_PATH" "/Applications/气泡音.app"; \
	codesign --force --deep --sign - "/Applications/气泡音.app"; \
	echo "Installed /Applications/气泡音.app"

test:
	cd Packages/TelegramDesignSystem && swift test
	cd Packages/Support && swift test
	cd Packages/QishuiCore && swift test

bump:
	./Scripts/bump-version.sh $(VERSION)

appcast:
	./Scripts/generate-appcast.sh

clean:
	rm -rf QishuiMac.xcodeproj build DerivedData
