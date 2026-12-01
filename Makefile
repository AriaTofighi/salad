# SPDX-License-Identifier: GPL-3.0-or-later

# With only the Command Line Tools installed, SwiftPM doesn't find Swift Testing on its own.
DEV_DIR := $(shell xcode-select -p 2>/dev/null)
ifneq (,$(findstring CommandLineTools,$(DEV_DIR)))
  CLT_FW  := $(DEV_DIR)/Library/Developer/Frameworks
  CLT_LIB := $(DEV_DIR)/Library/Developer/usr/lib
  TEST_FLAGS := -Xswiftc -F -Xswiftc $(CLT_FW) -Xlinker -F -Xlinker $(CLT_FW) \
                -Xlinker -rpath -Xlinker $(CLT_FW) -Xlinker -rpath -Xlinker $(CLT_LIB)
  # From the macOS 27 SDK, SwiftUI's @State is a macro whose plugin ships only with Xcode, so
  # build against the macOS 26 SDK the Command Line Tools also include. Override with SDKROOT.
  SDK26 := $(lastword $(sort $(wildcard $(DEV_DIR)/SDKs/MacOSX26.*.sdk)))
  ifneq (,$(SDK26))
    SDKROOT ?= $(SDK26)
    export SDKROOT
  endif
endif

FORMAT_PATHS := Package.swift App Sources Tests

.PHONY: build test app release run lint format icon cert update-keys clean

build:            ## Build the debug binary
	swift build

test:             ## Run unit tests
	swift test $(TEST_FLAGS)

app:              ## Assemble and sign build/debug/Salad.app
	@Scripts/bundle.sh debug

release:          ## Assemble and sign build/release/Salad.app
	Scripts/bundle.sh release

run: app          ## Build the app and launch it
	@# Quit any running Salad first (it's fine if none is) and wait, so `open` starts the new build.
	@if pkill -x Salad; then while pgrep -x Salad >/dev/null; do sleep 0.1; done; fi
	@open build/debug/Salad.app

lint:             ## Check formatting (fails on any difference)
	swift format lint --strict --recursive $(FORMAT_PATHS)

format:           ## Reformat sources in place
	swift format --in-place --recursive $(FORMAT_PATHS)

icon:             ## Regenerate Resources/AppIcon.icns
	Scripts/make-icon.sh

cert:             ## One-time: create the self-signed signing certificate
	Scripts/create-signing-cert.sh

update-keys:      ## One-time: create the key pair that signs updates
	Scripts/create-update-keys.sh

clean:
	swift package clean
	rm -rf build
