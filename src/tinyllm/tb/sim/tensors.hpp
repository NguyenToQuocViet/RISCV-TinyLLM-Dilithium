#pragma once

#include "clock.hpp"

#include <fstream>
#include <map>
#include <type_traits>
#include <vector>

struct Fixture {
    std::map<std::string, std::vector<int64_t>> tensors;
    explicit Fixture(const char* path) {
        std::ifstream input(path, std::ios::binary);
        auto load = [&](auto& value) {
            check(bool(input.read(reinterpret_cast<char*>(&value), sizeof(value))), "short golden fixture");
        };
        uint32_t groups;
        load(groups);
        while (groups--) {
            uint32_t length, elements, bytes;
            load(length);
            load(elements);
            load(bytes);
            std::string name(length, '\0');
            check(bool(input.read(name.data(), length)), "short tensor name");
            auto& tensor = tensors[name];
            tensor.resize(elements);
            for (auto& element : tensor) {
                if (bytes == 8) load(element);
                else {
                    int32_t value;
                    load(value);
                    element = value;
                }
            }
        }
    }
    auto operator()(const std::string& name, size_t element) const {
        return tensors.at(name).at(element);
    }
};

template<class Bus>
uint32_t get(const Bus& bus, unsigned offset, unsigned width) {
    uint32_t value;
    if constexpr (std::is_integral_v<Bus>) {
        value = uint32_t(uint64_t(bus) >> offset);
    } else {
        const unsigned shift = offset % 32;
        value = bus[offset/32] >> shift;
        if (shift + width > 32) value |= bus[offset/32+1] << (32-shift);
    }
    return value & uint32_t((uint64_t{1} << width) - 1);
}

template<class Bus>
void put(Bus& bus, unsigned offset, unsigned width, uint32_t value) {
    for (unsigned i = 0; i < width; ++i) {
        const auto bit = uint32_t{1} << ((offset+i)%32);
        auto& limb = bus[(offset+i)/32];
        if ((value >> i) & 1) limb |= bit;
        else limb &= ~bit;
    }
}

