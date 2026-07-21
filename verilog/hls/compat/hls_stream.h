#pragma once

#include <cstddef>
#include <queue>
#include <stdexcept>

namespace hls
{
template <typename T>
class stream
{
    std::queue<T> queue_;

public:
    stream() = default;
    explicit stream(const char*) {}

    bool empty() const
    {
        return queue_.empty();
    }

    std::size_t size() const
    {
        return queue_.size();
    }

    void write(const T& value)
    {
        queue_.push(value);
    }

    T read()
    {
        if (queue_.empty())
            throw std::underflow_error("read from empty hls::stream");
        T value = queue_.front();
        queue_.pop();
        return value;
    }
};
}

