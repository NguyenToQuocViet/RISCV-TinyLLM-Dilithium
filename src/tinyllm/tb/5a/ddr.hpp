#pragma once

#include "sim.hpp"

#include <algorithm>
#include <array>
#include <deque>
#include <fstream>
#include <map>
#include <vector>

constexpr unsigned beat_bytes = 64;
using Word = std::array<uint8_t, beat_bytes>;

struct Request {
    uint32_t address;
    unsigned beats;
};

struct WriteBeat {
    Word data;
    bool last;
};

struct Response {
    unsigned tx, beat;
    Word data{};
    bool last = false;
    unsigned code = 0;
};

struct Fault {
    char channel;
    unsigned tx, beat;
    std::string kind;
    unsigned code;
    bool used = false;
};

struct Block {
    char channel;
    unsigned first, end;
};

struct Region {
    uint32_t address;
    uint64_t offset, size;
};

struct Schedule {
    std::vector<Block> blocks;
    std::vector<Fault> faults;
    std::vector<Region> regions;

    explicit Schedule(const char* path) {
        std::ifstream in(path);
        check(bool(in), "cannot read resolved schedule");
        char type;
        while (in >> type) {
            switch (type) {
            case 'S': {
                auto& b = blocks.emplace_back();
                in >> b.channel >> b.first >> b.end;
                break;
            }
            case 'F': {
                auto& f = faults.emplace_back();
                in >> f.channel >> f.tx >> f.beat >> f.kind >> f.code;
                break;
            }
            case 'M': {
                auto& r = regions.emplace_back();
                in >> r.address >> r.offset >> r.size;
                break;
            }
            default: throw std::runtime_error("invalid resolved schedule record");
            }
            check(bool(in), "incomplete resolved schedule record");
        }
        check(in.eof(), "invalid resolved schedule");
    }

    bool blocked(char channel, unsigned edge) const {
        return std::any_of(blocks.begin(), blocks.end(), [=](const Block& block) {
            return block.channel == channel && edge >= block.first && edge < block.end;
        });
    }

    Fault* fault(char channel, unsigned tx, unsigned beat, const std::string& kind) {
        for (auto& f : faults)
            if (!f.used && f.channel == channel && f.tx == tx && f.beat == beat && f.kind == kind)
                return &f;
        return nullptr;
    }
};

class ByteMemory {
    std::map<uint32_t, Word> changes;
    std::ifstream image;
    const std::vector<Region>& regions;

public:
    ByteMemory(const std::string& path, const std::vector<Region>& regions) : regions(regions) {
        if (path != "-") {
            image.open(path, std::ios::binary);
            check(bool(image), "cannot open DDR image");
        }
    }

    Word load(uint32_t addr) {
        if (const auto found = changes.find(addr); found != changes.end()) return found->second;
        Word word;
        for (unsigned i = 0; i < word.size(); ++i) word[i] = uint8_t((addr + i) * 29 + 7);
        for (const auto& region : regions) {
            const auto first = std::max<uint64_t>(addr, region.address);
            const auto end = std::min<uint64_t>(uint64_t(addr) + beat_bytes,
                                                region.address + region.size);
            if (first >= end) continue;
            image.seekg(region.offset + first - region.address);
            image.read(reinterpret_cast<char*>(word.data() + (first - addr)), end - first);
            check(bool(image), "short DDR image read");
        }
        return word;
    }

    void store(uint32_t addr, const Word& word) { changes[addr] = word; }
};

class Ddr {
    struct Read {
        Request req;
        unsigned tx, beat = 0;
    };
    struct Write {
        Request req;
        unsigned tx, beat = 0;
    };
    std::deque<Read> reads;
    std::deque<Write> addresses;
    std::deque<WriteBeat> data;
    std::deque<Response> replies;
    unsigned next_read = 0, next_write = 0;
    bool r_consumes = false, b_consumes = false;
    std::optional<Response> duplicate;

    Response read(const Read& active) {
        return {active.tx, active.beat, memory.load(active.req.address + active.beat * beat_bytes),
                active.beat + 1 == active.req.beats, 0};
    }

    void mutate(char channel, Response& response) {
        if (auto* fault = schedule.fault(channel, response.tx, response.beat, "response")) {
            response.code = fault->code;
            fault->used = true;
        }
        if (auto* fault = schedule.fault(channel, response.tx, response.beat, "missing_last")) {
            response.last = false;
            fault->used = true;
        }
    }

public:
    Schedule& schedule;
    ByteMemory memory;
    std::optional<Response> r, b;

    Ddr(Schedule& schedule, const char* path) : schedule(schedule), memory(path, schedule.regions) {}

    bool empty() const {
        return reads.empty() && addresses.empty() && data.empty() && replies.empty() &&
               !r && !b && !duplicate;
    }

    void drive(unsigned edge, const std::optional<Request>& ar, const std::optional<Request>& aw) {
        if (!r && !schedule.blocked('r', edge)) {
            r_consumes = false;
            if (duplicate) {
                r = duplicate;
                duplicate.reset();
            } else if (reads.empty() && ar) {
                if (auto* f = schedule.fault('r', next_read, 0, "early")) {
                    r = read({*ar, next_read});
                    f->used = true;
                }
            } else if (!reads.empty()) {
                r = read(reads.front());
                r_consumes = true;
                if (auto* f = schedule.fault('r', r->tx, r->beat, "reorder"); f && reads.size() > 1) {
                    r = read(reads[1]);
                    r_consumes = false;
                    f->used = true;
                }
                if (r->last) {
                    if (auto* f = schedule.fault('r', r->tx, r->beat, "repeat_last")) {
                        duplicate = r;
                        f->used = true;
                    }
                }
                mutate('r', *r);
            }
        }
        if (!b && !schedule.blocked('b', edge)) {
            b_consumes = false;
            if (replies.empty() && aw) {
                if (auto* f = schedule.fault('b', next_write, 0, "early")) {
                    b = Response{next_write, 0};
                    f->used = true;
                }
            } else if (!replies.empty()) {
                b = replies.front();
                b_consumes = true;
                if (auto* f = schedule.fault('b', b->tx, 0, "reorder"); f && replies.size() > 1) {
                    b = replies[1];
                    b_consumes = false;
                    f->used = true;
                }
                mutate('b', *b);
            }
        }
    }

    void commit(bool reset, unsigned fire, const std::optional<Request>& ar,
                const std::optional<Request>& aw, const std::optional<WriteBeat>& w) {
        if (reset) {
            reads.clear();
            addresses.clear();
            data.clear();
            replies.clear();
            r.reset();
            b.reset();
            duplicate.reset();
            next_read = next_write = 0;
            return;
        }
        if (fire & 8) {
            if (r_consumes && ++reads.front().beat == reads.front().req.beats) reads.pop_front();
            r.reset();
        }
        if (fire & 16) {
            if (b_consumes) replies.pop_front();
            b.reset();
        }
        if (fire & 1) reads.push_back({*ar, next_read++});
        if (fire & 2) addresses.push_back({*aw, next_write++});
        if (fire & 4) data.push_back(*w);
        while (!addresses.empty() && !data.empty()) {
            auto& write = addresses.front();
            const auto& word = data.front();
            const bool last = write.beat + 1 == write.req.beats;
            check(last == word.last, std::string(last ? "W_MISSING_LAST" : "W_EARLY_LAST") +
                  " tx=" + std::to_string(write.tx) + " beat=" + std::to_string(write.beat));
            memory.store(write.req.address + write.beat * beat_bytes, word.data);
            data.pop_front();
            ++write.beat;
            if (last) {
                replies.push_back({write.tx, 0});
                addresses.pop_front();
            }
        }
    }
};
