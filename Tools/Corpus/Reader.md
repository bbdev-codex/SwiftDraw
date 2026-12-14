# Field notes from the observatory

![Observatory mark](Fixtures/visual/brand.svg)

The spectrometer records a reading every fifteen seconds. The controller checks
each reading before writing a sample to disk. Invalid values go back to the
collector for another measurement.

![Sample validation and retry flow](Fixtures/diagrams/mermaid-12.4.1.svg)

## Instrument setup

The prism splits the incoming beam into a range of wavelengths. The red ray
appears above the violet ray at the right edge of the diagram.

<img src="Fixtures/publication/optics.svg" alt="Light passing through a prism" width="420">

## Results

Our first station recorded the most samples in September. At the second
station, shown in red, the peak occurred in June.

![Two stations throughout the year][chart]

## Appendix

The first label uses a pixel font embedded in the file. The second uses
the system's Helvetica.

![Font comparison](Fixtures/text/embedded-font.svg)

[chart]: Fixtures/publication/chart.svg "Observations"
