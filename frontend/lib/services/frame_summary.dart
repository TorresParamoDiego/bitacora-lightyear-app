class FrameSummary {
  int count = 0;
  int slow = 0;
  int uiSlow = 0;
  int rasterSlow = 0;
  int peakUi = 0;
  int peakRaster = 0;
  int over60Hz = 0;

  void record(int ui, int raster, double hz) {
    final budget = 1000000 / hz;
    count++;
    if (ui > budget) uiSlow++;
    if (raster > budget) rasterSlow++;
    if (ui > budget || raster > budget) slow++;
    if (ui > 1000000 / 60 || raster > 1000000 / 60) over60Hz++;
    if (ui > peakUi) peakUi = ui;
    if (raster > peakRaster) peakRaster = raster;
  }

  String report(double hz) {
    return 'Fluidez | ${hz.toStringAsFixed(1)} Hz | fuera $slow/$count | '
        'UI $uiSlow (máx ${(peakUi / 1000).toStringAsFixed(1)} ms) | '
        'raster $rasterSlow (máx ${(peakRaster / 1000).toStringAsFixed(1)} ms) | '
        'sobre 16.7 ms $over60Hz';
  }
}
