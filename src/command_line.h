#ifndef TINY_FORWARD_COMMAND_LINE_H
#define TINY_FORWARD_COMMAND_LINE_H
#include <windows.h>
#include <stddef.h>

/* Returns a heap buffer, or NULL on allocation/Windows command-line overflow. */
wchar_t *tf_command_line(size_t count, const wchar_t *const *args);
#endif
