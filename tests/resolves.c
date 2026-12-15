/*
 * Reads symbol names from standard input, one in each line, as nm prints them. Prints each name
 * that no loaded library has. Each argument is a library to load first.
 */
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv)
{
    char name[4096];

    for (int index = 1; index < argc; index++) {
        if (dlopen(argv[index], RTLD_NOW | RTLD_GLOBAL) == NULL) {
            fprintf(stderr, "error: %s does not load: %s\n", argv[index], dlerror());
            return 1;
        }
    }

    while (fgets(name, sizeof name, stdin) != NULL) {
        name[strcspn(name, "\n")] = '\0';

        if (name[0] == '_' && dlsym(RTLD_DEFAULT, name + 1) == NULL) {
            puts(name);
        }
    }

    return 0;
}
