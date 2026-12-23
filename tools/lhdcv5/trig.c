__attribute__((visibility("hidden"))) double Lb0209d5c(double x, int cos) {
  const double pi = 3.141592653589793;
  if (cos)
    x += pi / 2;
  int n = (int)(x / pi + (x >= 0 ? 0.5 : -0.5));
  x -= n * pi;
  double t = x, s = x;
  for (int i = 2; i <= 22; i += 2) {
    t *= -x * x / (i * (i + 1));
    s += t;
  }
  return (n & 1) ? -s : s;
}
