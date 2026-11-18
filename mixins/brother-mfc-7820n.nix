{
  hardware.printers = {
    ensureDefaultPrinter = "Brother-MFC-7820N";
    ensurePrinters = [
      {
        name = "Brother-MFC-7820N";
        description = "Brother MFC-7820N";
        deviceUri = "socket://BROTHE7820.local:9100";
        # This model prints correctly with brlaser's generic monochrome PPD.
        model = "drv:///brlaser.drv/br0000.ppd";
        ppdOptions = {
          PageSize = "Letter";
          Resolution = "600dpi";
        };
      }
    ];
  };
}
