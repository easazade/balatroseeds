// Supply Clang's OpenCL math symbols when running the capture on the CPU.
double floor(double x) { return __builtin_floor(x); }
double round(double x) { return __builtin_round(x); }
double pow(double x, double y) { return __builtin_pow(x, y); }
double sqrt(double x) { return __builtin_sqrt(x); }
unsigned abs(int x) { return __builtin_abs(x); }

extern "C" int capture();
int main() { return capture(); }
