.PHONY: project build release install test bump appcast clean

VERSION ?= patch

project:
	xcodegen generate

build: project
	xcodebuild -project Qipao.xcodeproj -scheme Qipao -configuration Debug -destination 'platform=macOS,arch=arm64' ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build

release: project
	xcodebuild -project Qipao.xcodeproj -scheme Qipao -configuration Release -destination 'platform=macOS,arch=arm64' ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build

install: release
	@APP_PATH="$$(xcodebuild -project Qipao.xcodeproj -scheme Qipao -configuration Release -destination 'platform=macOS,arch=arm64' -showBuildSettings | awk -F ' = ' '/TARGET_BUILD_DIR/ {print $$2; exit}')/气泡音.app"; \
	rm -rf "/Applications/气泡音.app"; \
	cp -R "$$APP_PATH" "/Applications/气泡音.app"; \
	codesign --force --sign - "/Applications/气泡音.app/Contents/Frameworks/libMetaSecML.dylib"; \
	codesign --force --sign - "/Applications/气泡音.app"; \
	echo "Installed /Applications/气泡音.app"

test:
	cd Packages/TelegramDesignSystem && swift test
	cd Packages/Support && swift test
	cd Packages/QipaoCore && swift test

bump:
	./Scripts/bump-version.sh $(VERSION)

appcast:
	./Scripts/generate-appcast.sh

clean:
	rm -rf Qipao.xcodeproj build DerivedData
