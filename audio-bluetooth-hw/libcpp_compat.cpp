extern "C" __attribute__((noreturn)) void abort(void);

namespace std {
inline namespace __1 {

__attribute__((noreturn)) void __libcpp_verbose_abort(char const*, ...) noexcept {
    abort();
}

unsigned long __hash_memory(const void* ptr, unsigned long size) noexcept {
    const unsigned char* p = static_cast<const unsigned char*>(ptr);
    unsigned long long h = 14695981039346656037ULL;
    for (unsigned long i = 0; i < size; ++i) {
        h ^= p[i];
        h *= 1099511628211ULL;
    }
    return static_cast<unsigned long>(h);
}

}  // namespace __1
}  // namespace std
