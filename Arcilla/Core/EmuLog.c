#include "EmuLog.h"

#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static FILE *archivo;
static pthread_mutex_t cerrojo = PTHREAD_MUTEX_INITIALIZER;
static long lineas;

void EmuLogOpen(const char *path) {
    pthread_mutex_lock(&cerrojo);
    if (archivo) fclose(archivo);
    archivo = fopen(path, "w");
    lineas = 0;
    pthread_mutex_unlock(&cerrojo);
}

void EmuLogClose(void) {
    pthread_mutex_lock(&cerrojo);
    if (archivo) fclose(archivo);
    archivo = NULL;
    pthread_mutex_unlock(&cerrojo);
}

void EmuLogV(const char *fmt, va_list args) {
    pthread_mutex_lock(&cerrojo);
    // Un límite para que un núcleo muy hablador no llene el iPhone
    if (archivo && lineas < 20000) {
        struct timespec ts;
        clock_gettime(CLOCK_MONOTONIC, &ts);
        fprintf(archivo, "[%5ld.%03ld] ", (long)ts.tv_sec % 100000, ts.tv_nsec / 1000000);
        va_list copia;
        va_copy(copia, args);
        vfprintf(archivo, fmt, copia);
        va_end(copia);
        size_t n = strlen(fmt);
        if (n == 0 || fmt[n - 1] != '\n') fputc('\n', archivo);
        fflush(archivo);
        lineas++;
    }
    va_list copia2;
    va_copy(copia2, args);
    vfprintf(stderr, fmt, copia2);
    va_end(copia2);
    pthread_mutex_unlock(&cerrojo);
}

void EmuLog(const char *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    EmuLogV(fmt, args);
    va_end(args);
}
