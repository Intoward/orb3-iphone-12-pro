// orb3_vocab — convert/compare ORB vocabularies (text <-> ORBVOCB1 binary).
//
//   orb3_vocab convert ORBvoc.txt ORBvoc.bin
//   orb3_vocab compare ORBvoc.txt ORBvoc.bin
//
// Copyright (C) 2026 ORB3 iPhone contributors. Licensed under the GNU GPL v3 (see LICENSE).

#include "ORBVocabulary.h"

#include <chrono>
#include <algorithm>
#include <cstring>
#include <iostream>
#include <memory>
#include <string>

using ORB_SLAM3::ORBVocabulary;

static bool endsWith(const std::string& s, const std::string& suffix) {
    return s.size() >= suffix.size() && s.compare(s.size() - suffix.size(), suffix.size(), suffix) == 0;
}

static std::unique_ptr<ORBVocabulary> load(const std::string& path) {
    auto voc = std::make_unique<ORBVocabulary>();
    const auto t0 = std::chrono::steady_clock::now();
    const bool ok = endsWith(path, ".bin") ? voc->loadFromBinaryFile(path) : voc->loadFromTextFile(path);
    const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
    if (!ok) {
        std::cerr << "failed to load " << path << "\n";
        return nullptr;
    }
    std::cout << "loaded " << path << " in " << ms << " ms: " << voc->size() << " words, k=" << voc->getBranchingFactor()
              << " L=" << voc->getDepthLevels() << "\n";
    return voc;
}

// Compares two vocabularies by transforming a fixed set of pseudo-random descriptors with both
// and checking that every descriptor maps to the same word with the same weight.
static int compare(ORBVocabulary& a, ORBVocabulary& b) {
    if (a.size() != b.size()) {
        // Expected when comparing against ORBvoc.txt: the upstream text loader turns the file's
        // trailing newline into one bogus extra word. The binary converter skips it.
        std::cout << "note: word count differs: " << a.size() << " vs " << b.size() << "\n";
    }
    uint32_t state = 12345;
    int mismatches = 0;
    for (int batch = 0; batch < 50; ++batch) {
        std::vector<cv::Mat> descriptors;
        for (int i = 0; i < 400; ++i) {
            cv::Mat d(1, 32, CV_8U);
            for (int j = 0; j < 32; ++j) {
                state = state * 1664525u + 1013904223u;
                d.at<uint8_t>(0, j) = (uint8_t)(state >> 24);
            }
            descriptors.push_back(d);
        }
        DBoW2::BowVector va, vb;
        a.transform(descriptors, va);
        b.transform(descriptors, vb);
        if (va.size() != vb.size()) {
            ++mismatches;
            continue;
        }
        for (auto ia = va.begin(), ib = vb.begin(); ia != va.end(); ++ia, ++ib)
            if (ia->first != ib->first || std::abs(ia->second - ib->second) > 1e-9)
                ++mismatches;
    }
    const unsigned int common = std::min(a.size(), b.size());
    for (DBoW2::WordId w = 0; w < common; w += 997) {
        if (std::abs(a.getWordWeight(w) - b.getWordWeight(w)) > 1e-9 || cv::norm(a.getWord(w), b.getWord(w), cv::NORM_HAMMING) != 0)
            ++mismatches;
    }
    std::cout << (mismatches ? "MISMATCH" : "identical") << " (" << mismatches << " differences)\n";
    return mismatches ? 1 : 0;
}

int main(int argc, char** argv) {
    if (argc != 4) {
        std::cerr << "usage: orb3_vocab convert <in.txt> <out.bin> | compare <a> <b>\n";
        return 2;
    }
    const std::string cmd = argv[1];
    auto a = load(argv[2]);
    if (!a)
        return 1;
    if (cmd == "convert") {
        if (!a->saveToBinaryFile(argv[3])) {
            std::cerr << "failed to write " << argv[3] << "\n";
            return 1;
        }
        std::cout << "wrote " << argv[3] << "\n";
        return 0;
    }
    if (cmd == "compare") {
        auto b = load(argv[3]);
        return b ? compare(*a, *b) : 1;
    }
    std::cerr << "unknown command " << cmd << "\n";
    return 2;
}
