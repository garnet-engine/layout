CXX ?= c++
CXXFLAGS ?= -O2 -std=c++20 -fPIC
AR ?= ar
SOURCES = $(shell find vendor/yoga -name '*.cpp') bridge.cpp
HEADERS = $(shell find vendor/yoga -name '*.h')
OBJECTS = $(SOURCES:.cpp=.o)
all: libgarnet-yoga.a
libgarnet-yoga.a: $(OBJECTS)
	$(AR) rcs $@ $^
%.o: %.cpp $(HEADERS)
	$(CXX) $(CXXFLAGS) -Ivendor -c $< -o $@
.PHONY: all
