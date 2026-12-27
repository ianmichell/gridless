SWIFT_FILES := Package.swift Sources Tests Operations/Icon.swift

.PHONY: check lint test format app
check: lint test
	git diff --check
	git diff --cached --check

lint:
	xcrun swift-format lint --strict --recursive $(SWIFT_FILES)

test:
	swift test -Xswiftc -warnings-as-errors

format:
	xcrun swift-format format --in-place --recursive $(SWIFT_FILES)

app:
	bash Operations/build-app.sh
