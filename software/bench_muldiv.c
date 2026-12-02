// bench_muldiv.c -- cycle benchmark for multiply/divide-heavy C code.
//
// Compare an rv32i build (gcc calls libgcc's software __mulsi3/__divsi3/...)
// against rv32im (hardware MUL/DIV). KERNEL selects one kernel, or 0 = all.
//
//   rv32i : riscv64-elf-gcc -march=rv32i  -mabi=ilp32 -O2 -nostdlib -ffreestanding \
//             -T link.ld crt0.s bench_muldiv.c -lgcc -DKERNEL=0 -o bench_i.elf
//   rv32im: riscv64-elf-gcc -march=rv32im -mabi=ilp32 -O2 -nostdlib -ffreestanding \
//             -T link.ld crt0.s bench_muldiv.c -lgcc -DKERNEL=0 -o bench_im.elf
//
// Run with +halt_watch; the HALT line gives the cycle count. The program
// prints one checksum line, which must be identical across builds.
//
// Kernels:
//   1 matmul  : 8x8 int matrix multiply            (512 mul)
//   2 itoa    : 64 numbers to decimal              (~600 divu + remu by 10)
//   3 hash    : 256 rounds of a multiplicative hash (512 mul, mulhu)
//   4 gcd     : 32 gcd() calls                      (remu-heavy, data-dependent)

#ifndef KERNEL
#define KERNEL 0
#endif

#define UART_TX     (*(volatile unsigned int *)0xFFFF0000)
#define UART_STATUS (*(volatile unsigned int *)0xFFFF0008)
#define UART_ST_TX_BUF_EMPTY  0x00000004
#define UART_ST_TX_BUF_FULL   0x00000008
#define EXIT (*(volatile unsigned int *)0xFFFDFFFC)

static void putc_(char c) {
  while (UART_STATUS & UART_ST_TX_BUF_FULL) { }
  UART_TX = (unsigned int)c;
}

// hex printing only: no divides outside the kernels
static void print_hex(unsigned int n) {
  for (int i = 28; i >= 0; i -= 4) {
    unsigned int d = (n >> i) & 0xF;
    putc_(d < 10 ? '0' + d : 'A' + d - 10);
  }
}

static void exit_(void) {
  while (!(UART_STATUS & UART_ST_TX_BUF_EMPTY)) { }
  EXIT = 0xC0DEDEADu;
}

// volatile seeds so gcc cannot precompute the kernels
volatile unsigned int seed = 0x1234567u;

#define N 8
static int A[N][N], B[N][N], C[N][N];

static unsigned int k_matmul(void) {
  unsigned int s = seed;
  for (int i = 0; i < N; i++)
    for (int j = 0; j < N; j++) {
      s = s * 1103515245u + 12345u;
      A[i][j] = (int)(s >> 16) - 32768;
      s = s * 1103515245u + 12345u;
      B[i][j] = (int)(s >> 16) - 32768;
    }
  for (int i = 0; i < N; i++)
    for (int j = 0; j < N; j++) {
      int acc = 0;
      for (int k = 0; k < N; k++) acc += A[i][k] * B[k][j];
      C[i][j] = acc;
    }
  unsigned int sum = 0;
  for (int i = 0; i < N; i++)
    for (int j = 0; j < N; j++) sum ^= (unsigned int)C[i][j] + (unsigned int)(i << 8 | j);
  return sum;
}

static unsigned int k_itoa(void) {
  unsigned int s = seed, sum = 0;
  char buf[12];
  for (int n = 0; n < 64; n++) {
    s = s * 1664525u + 1013904223u;
    unsigned int v = s;
    int i = 0;
    do { buf[i++] = (char)('0' + v % 10); v /= 10; } while (v);
    while (i > 0) sum = sum * 31u + (unsigned char)buf[--i];
  }
  return sum;
}

static unsigned int k_hash(void) {
  unsigned int h = seed, acc = 0;
  for (int i = 0; i < 256; i++) {
    h ^= h >> 15;
    h *= 0x2C1B3C6Du;
    h ^= h >> 12;
    h *= 0x297A2D39u;
    acc += (unsigned int)(((unsigned long long)h * 0x9E3779B9u) >> 32);  // mulhu
  }
  return acc ^ h;
}

static unsigned int gcd(unsigned int a, unsigned int b) {
  while (b) { unsigned int t = a % b; a = b; b = t; }
  return a;
}

static unsigned int k_gcd(void) {
  unsigned int s = seed, sum = 0;
  for (int i = 0; i < 32; i++) {
    s = s * 1664525u + 1013904223u;
    unsigned int a = s >> 1;
    s = s * 1664525u + 1013904223u;
    unsigned int b = (s >> 8) | 1u;
    sum += gcd(a, b);
  }
  return sum;
}

int main(void) {
  unsigned int r = 0;
#if KERNEL == 0 || KERNEL == 1
  r ^= k_matmul();
#endif
#if KERNEL == 0 || KERNEL == 2
  r ^= k_itoa();
#endif
#if KERNEL == 0 || KERNEL == 3
  r ^= k_hash();
#endif
#if KERNEL == 0 || KERNEL == 4
  r ^= k_gcd();
#endif
  print_hex(r);
  putc_('\n');
  exit_();
  return 0;
}
