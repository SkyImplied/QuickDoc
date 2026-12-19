#include <stdint.h>
#include <stddef.h>
// Inputs are borrowed for the call. Status 2 requests a password, 1 returns a UTF-8 error.
int32_t qd_archive(const char *operation, const uint8_t *paths, size_t length,
                   const char *destination, const char *password, uint8_t *error, size_t capacity);
