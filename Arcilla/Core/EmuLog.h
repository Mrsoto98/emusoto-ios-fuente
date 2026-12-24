// Registro de diagnóstico: todo lo que pasa con el motor se escribe en Documentos/registro.txt
// (visible en Archivos → En mi iPhone → emusoto) para poder depurar sin un Mac.
#pragma once
#include <stdarg.h>

#ifdef __cplusplus
extern "C" {
#endif

void EmuLogOpen(const char *path);
void EmuLogClose(void);
void EmuLog(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
void EmuLogV(const char *fmt, va_list args);

#ifdef __cplusplus
}
#endif
