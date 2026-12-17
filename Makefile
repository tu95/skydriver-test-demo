.PHONY: build install test clean

build:
	./build.sh

install:
	./build.sh --install

test:
	swiftc -O -warnings-as-errors -framework Cocoa -framework CoreGraphics \
		src/ProcessResolver.swift \
		src/EventModels.swift \
		src/EventLogWriter.swift \
		tests/test_classifier.swift \
		-o test_classifier
	./test_classifier

clean:
	rm -rf SkyDriverTestDemo.app SkyDriverTestDemo test_classifier
