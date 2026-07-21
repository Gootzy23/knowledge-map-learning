#pragma once

#include <cstdint>
#include <type_traits>

// Minimal C-simulation compatibility for the subset of Xilinx ap_int used by
// this tutorial. It intentionally supports widths up to 64 bits only.
template <int W>
class ap_int;

template <int W>
class ap_uint
{
    static_assert(W > 0 && W <= 64, "compat ap_uint supports widths 1..64");

    static constexpr std::uint64_t mask_value()
    {
        return W == 64 ? ~std::uint64_t(0) : ((std::uint64_t(1) << W) - 1);
    }

    std::uint64_t bits_ = 0;

    void normalize()
    {
        bits_ &= mask_value();
    }

public:
    class range_ref
    {
        ap_uint& owner_;
        unsigned hi_;
        unsigned lo_;

        std::uint64_t field_mask() const
        {
            const unsigned width = hi_ - lo_ + 1;
            return width == 64 ? ~std::uint64_t(0) : ((std::uint64_t(1) << width) - 1);
        }

    public:
        range_ref(ap_uint& owner, unsigned hi, unsigned lo)
            : owner_(owner), hi_(hi), lo_(lo)
        {
        }

        template <typename T>
        range_ref& operator=(const T& value)
        {
            const std::uint64_t mask = field_mask();
            owner_.bits_ = (owner_.bits_ & ~(mask << lo_))
                         | ((static_cast<std::uint64_t>(value) & mask) << lo_);
            owner_.normalize();
            return *this;
        }

        operator std::uint64_t() const
        {
            return (owner_.bits_ >> lo_) & field_mask();
        }
    };

    class range_cref
    {
        const ap_uint& owner_;
        unsigned hi_;
        unsigned lo_;

    public:
        range_cref(const ap_uint& owner, unsigned hi, unsigned lo)
            : owner_(owner), hi_(hi), lo_(lo)
        {
        }

        operator std::uint64_t() const
        {
            const unsigned width = hi_ - lo_ + 1;
            const std::uint64_t mask = width == 64
                ? ~std::uint64_t(0)
                : ((std::uint64_t(1) << width) - 1);
            return (owner_.bits_ >> lo_) & mask;
        }
    };

    ap_uint() = default;
    ap_uint(const ap_uint&) = default;
    ap_uint& operator=(const ap_uint&) = default;

    template <typename T>
    ap_uint(const T& value) : bits_(static_cast<std::uint64_t>(value))
    {
        normalize();
    }

    template <typename T>
    ap_uint& operator=(const T& value)
    {
        bits_ = static_cast<std::uint64_t>(value);
        normalize();
        return *this;
    }

    template <typename T>
    ap_uint& operator+=(const T& value)
    {
        bits_ += static_cast<std::uint64_t>(value);
        normalize();
        return *this;
    }

    operator std::uint64_t() const
    {
        return bits_;
    }

    range_ref operator()(unsigned hi, unsigned lo)
    {
        return range_ref(*this, hi, lo);
    }

    range_cref operator()(unsigned hi, unsigned lo) const
    {
        return range_cref(*this, hi, lo);
    }
};

template <int W>
class ap_int
{
    static_assert(W > 0 && W <= 64, "compat ap_int supports widths 1..64");

    static constexpr std::uint64_t mask_value()
    {
        return W == 64 ? ~std::uint64_t(0) : ((std::uint64_t(1) << W) - 1);
    }

    std::uint64_t bits_ = 0;

    void normalize()
    {
        bits_ &= mask_value();
    }

public:
    ap_int() = default;
    ap_int(const ap_int&) = default;
    ap_int& operator=(const ap_int&) = default;

    template <typename T>
    ap_int(const T& value) : bits_(static_cast<std::uint64_t>(value))
    {
        normalize();
    }

    template <typename T>
    ap_int& operator=(const T& value)
    {
        bits_ = static_cast<std::uint64_t>(value);
        normalize();
        return *this;
    }

    template <typename T>
    ap_int& operator+=(const T& value)
    {
        bits_ += static_cast<std::uint64_t>(value);
        normalize();
        return *this;
    }

    operator std::int64_t() const
    {
        if (W == 64)
            return static_cast<std::int64_t>(bits_);
        const std::uint64_t sign = std::uint64_t(1) << (W - 1);
        return static_cast<std::int64_t>((bits_ ^ sign) - sign);
    }
};

