#pragma once
#include <array>
#include <charconv>
#include <optional>
#include <string_view>

using Version = std::array<unsigned,3>;

// A release has exactly three decimal components. Ignore a single line ending.
inline std::optional<Version> parseVersion(std::string_view text) {
    if(!text.empty() && text.back()=='\n') text.remove_suffix(1);
    if(!text.empty() && text.back()=='\r') text.remove_suffix(1);
    Version value{};
    for(size_t i=0; i<value.size(); ++i) {
        if(text.empty()) return {};
        const auto n = text.find('.');
        auto part = text.substr(0,n);
        if(part.empty() || (n==text.npos)!=(i==2)) return {};
        const auto end = part.data()+part.size();
        auto result = std::from_chars(part.data(),end,value[i]);
        if(result.ec!=std::errc{} || result.ptr!=end) return {};
        if(n!=text.npos) text.remove_prefix(n+1);
    }
    return value;
}
