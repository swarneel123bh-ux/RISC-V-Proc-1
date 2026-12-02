// m_ext_ctest.c -- RV32M check from C: gcc emits mul/div/rem for * / %.
//
// Build (must be rv32im, otherwise gcc calls libgcc helpers instead):
//   riscv64-elf-gcc -march=rv32im -mabi=ilp32 -O1 -nostdlib -ffreestanding \
//     -T link.ld crt0.s m_ext_ctest.c -o m_ext_ctest.elf
//   riscv64-elf-objcopy -O binary m_ext_ctest.elf m_ext_ctest.bin
// Check the .elf really uses M instructions:
//   riscv64-elf-objdump -d m_ext_ctest.elf | grep -E 'mul|div|rem'
// Run:
//   make -C rtl/proc -f proc.mk run PLUSARGS="+halt_watch +cycles=2000000"
// Prints "M-EXT PASS" or one "FAIL <id> got <x> exp <y>" line per failure.

#define UART_TX     (*(volatile unsigned int *)0xFFFF0000)
#define UART_STATUS (*(volatile unsigned int *)0xFFFF0008)
#define UART_ST_TX_BUF_EMPTY  0x00000004
#define UART_ST_TX_BUF_FULL   0x00000008
#define EXIT (*(volatile unsigned int *)0xFFFDFFFC)

void putchar(char c) {
  while (UART_STATUS & UART_ST_TX_BUF_FULL) { }
  UART_TX = (unsigned int)c;
}

void print_str(const char *s) {
  while (*s) putchar(*s++);
}

// Uses real / and % on purpose (exercises divu/remu by 10)
void print_hex(unsigned int n) {
  print_str("0x");
  for (int i = 28; i >= 0; i -= 4) {
    unsigned int d = (n >> i) & 0xF;
    putchar(d < 10 ? '0' + d : 'A' + d - 10);
  }
}

void print_uint(unsigned int n) {
  char buf[12];
  int i = 0;
  do { buf[i++] = '0' + (n % 10); n /= 10; } while (n);
  while (i > 0) putchar(buf[--i]);
}

void exit_(void) {
  while (!(UART_STATUS & UART_ST_TX_BUF_EMPTY)) { }
  EXIT = 0xC0DEDEADu;
}

static int errors = 0;

static void check(int id, unsigned int got, unsigned int exp) {
  if (got != exp) {
    errors++;
    print_str("FAIL ");
    print_uint(id);
    print_str(" got ");
    print_hex(got);
    print_str(" exp ");
    print_hex(exp);
    putchar('\n');
  }
}

// volatile so gcc can't constant-fold the operations away
volatile int          sa[] = { 20, -20,  20, -20, -7, 0x7FFFFFFF, (int)0x80000000, 1234, -20 };
volatile int          sb[] = {  3,   3,  -3,  -3,  2,         -1,               -1,    0,   0 };
volatile unsigned int ua[] = { 100, 5, 0xFFFFFFFFu, 0xFFFFFFECu, 1234, 0x80000000u };
volatile unsigned int ub[] = {   7, 7,          10,           3,    0, 0xFFFFFFFFu };

int main(void) {
  // ---- signed div / rem (truncate toward zero, rem takes dividend's sign) ----
  static const int exp_q[] = { 6, -6, -6,  6, -3, (int)0x80000001, (int)0x80000000,   -1,  -1 };
  static const int exp_r[] = { 2, -2,  2, -2, -1,               0,               0, 1234, -20 };
  for (int i = 0; i < 9; i++) {
    int a = sa[i], b = sb[i];
    int q = a / b;            // div
    int r = a % b;            // rem
    check(100 + i, (unsigned)q, (unsigned)exp_q[i]);
    check(200 + i, (unsigned)r, (unsigned)exp_r[i]);
  }

  // ---- unsigned div / rem ----
  static const unsigned int exp_uq[] = { 14, 0, 429496729, 0x5555554E, 0xFFFFFFFFu, 0 };
  static const unsigned int exp_ur[] = {  2, 5,         5,          2,        1234, 0x80000000u };
  for (int i = 0; i < 6; i++) {
    unsigned int a = ua[i], b = ub[i];
    check(300 + i, a / b, exp_uq[i]);   // divu
    check(400 + i, a % b, exp_ur[i]);   // remu
  }

  // ---- multiplies, incl. high halves via 64-bit products ----
  volatile int m1 = -2, m2 = 3;
  volatile unsigned int u1 = 0xFFFFFFFEu, u2 = 3;
  check(500, (unsigned)(m1 * m2), (unsigned)-6);                                     // mul
  check(501, (unsigned)(((long long)m1 * (long long)m2) >> 32), 0xFFFFFFFFu);        // mulh
  check(502, (unsigned)(((unsigned long long)u1 * u2) >> 32), 2);                    // mulhu
  check(503, (unsigned)(((long long)m1 * (unsigned long long)u2) >> 32), 0xFFFFFFFFu); // mulhsu

  // ---- a little "real" code: gcd + digit sum via % and / ----
  volatile unsigned int g1 = 1071, g2 = 462;
  unsigned int x = g1, y = g2;
  while (y) { unsigned int t = x % y; x = y; y = t; }
  check(600, x, 21);

  volatile unsigned int ds = 987654321;
  unsigned int n = ds, sum = 0;
  while (n) { sum += n % 10; n /= 10; }
  check(601, sum, 45);

  if (errors == 0) print_str("M-EXT PASS\n");
  else { print_str("M-EXT FAIL: "); print_uint(errors); print_str(" errors\n"); }
  exit_();
  return 0;
}
