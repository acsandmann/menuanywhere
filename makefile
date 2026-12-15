SRCS := $(shell find src -name '*.swift')

menuanywhere: $(SRCS) src/Info.plist
	swiftc -O -framework Cocoa -framework Carbon $(SRCS) \
		-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker src/Info.plist \
		-o menuanywhere
	codesign --force --sign - menuanywhere

clean:
	rm -f menuanywhere
format:
	swiftformat src

.PHONY: clean format
