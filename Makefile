.PHONY: project build release release-arm64 release-x86_64 install test bump appcast clean

VERSION ?= patch
HOST_ARCH := $(shell uname -m)

project:
	xcodegen generate

build: project
	xcodebuild -project Qipao.xcodeproj -scheme Qipao -configuration Debug -destination 'platform=macOS' ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build

release-arm64:
	chmod +x ./Scripts/build-release-arch.sh
	./Scripts/build-release-arch.sh arm64

release-x86_64:
	chmod +x ./Scripts/build-release-arch.sh
	./Scripts/build-release-arch.sh x86_64

release: release-arm64 release-x86_64

install: release-$(HOST_ARCH)
	@APP_PATH="build/DerivedData-$(HOST_ARCH)/Build/Products/Release/气泡音.app"; \
	rm -rf "/Applications/气泡音.app"; \
	cp -R "$$APP_PATH" "/Applications/气泡音.app"; \
	./Scripts/sign-app.sh "/Applications/气泡音.app"; \
	echo "Installed /Applications/气泡音.app ($(HOST_ARCH))"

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
