# Using our DSP Accelerator to Process Accelerometer Data

## Background Knowledge

Most accelerometers measure acceleration along 3 axes. Their output tells you how much a device is accelerating along each direction over time.

It is useful to convert that data to the frequency domain to instead answer:

> What frequencies are present in the acceleration, and how much of each frequency is present?

This is often used to monitor the behaviour of machines/structures and see how they behave at different frequencies for fault detection.

## Example Scenario: Vibrating Motor

**Case:** An accelerometer was attached to a motor. The following readings were given:

| Time (ms) | X | Y | Z |
|---|---:|---:|---:|
| 0 | 0.00000 | 0.03125 | 0.09375 |
| 1 | 0.09375 | 0.06250 | 0.06250 |
| 2 | 0.15625 | 0.03125 | 0.00000 |
| 3 | 0.09375 | -0.03125 | -0.06250 |
| 4 | 0.00000 | -0.06250 | -0.09375 |
| 5 | -0.09375 | -0.03125 | -0.06250 |
| 6 | -0.15625 | 0.03125 | 0.00000 |
| 7 | -0.09375 | 0.06250 | 0.06250 |

In Q3.5 format, these values are:

| Time (ms) | X | Y | Z |
|---|---:|---:|---:|
| 0 | 0 | 1 | 3 |
| 1 | 3 | 2 | 2 |
| 2 | 5 | 1 | 0 |
| 3 | 3 | -1 | -2 |
| 4 | 0 | -2 | -3 |
| 5 | -3 | -1 | -2 |
| 6 | -5 | 1 | 0 |
| 7 | -3 | 2 | 2 |

### Convert X-Axis Data to the Frequency Domain

1. **Input**

   <img src="./imgs/waveforms/use_example/x_axis/input.png">

2. **Butterfly**

   <img src="./imgs/waveforms/use_example/x_axis/bfly.png">

3. **8-Point Expansion + Magnitude**

   <img src="./imgs/waveforms/use_example/x_axis/mag.png">

4. **Output**

   <img src="./imgs/waveforms/use_example/x_axis/output.png">

**Result**

| Bin Frequency (Hz) | Magnitude (Q3.5) | Magnitude (Decimal) |
|---:|---:|---:|
| 0.000 | 0 | 0.00000 |
| 0.125 | 18 | 0.56250 |
| 0.250 | 0 | 0.00000 |
| 0.375 | 1 | 0.03125 |
| 0.500 | 0 | 0.00000 |
| -0.375 | 1 | 0.03125 |
| -0.250 | 0 | 0.00000 |
| -0.125 | 18 | 0.56250 |

### Convert Y-Axis Data to the Frequency Domain

<img src="./imgs/waveforms/use_example/y_axis.png">

**Result**

| Bin Frequency (Hz) | Magnitude (Q3.5) | Magnitude (Decimal) |
|---:|---:|---:|
| 0.000 | 3 | 0.09375 |
| 0.125 | 7 | 0.21875 |
| 0.250 | 2 | 0.06250 |
| 0.375 | 0 | 0.00000 |
| 0.500 | 0 | 0.00000 |
| -0.375 | 0 | 0.00000 |
| -0.250 | 2 | 0.06250 |
| -0.125 | 7 | 0.21875 |

### Convert Z-Axis Data to the Frequency Domain

<img src="./imgs/waveforms/use_example/z_axis.png">

**Result**

| Bin Frequency (Hz) | Magnitude (Q3.5) | Magnitude (Decimal) |
|---:|---:|---:|
| 0.000 | 0 | 0.00000 |
| 0.125 | 11 | 0.34375 |
| 0.250 | 0 | 0.00000 |
| 0.375 | 1 | 0.03125 |
| 0.500 | 0 | 0.00000 |
| -0.375 | 1 | 0.03125 |
| -0.250 | 0 | 0.00000 |
| -0.125 | 11 | 0.34375 |

## Final Results
| Bin Frequency (Hz) | X Magnitude | Y Magnitude | Z Magnitude |
|---|---|---|---|
| 0.000 | 0.00000 | 0.09375 | 0.00000 |
| 0.125 | 0.56250 | 0.21875 | 0.34375 |
| 0.250 | 0.00000 | 0.06250 | 0.00000 |
| 0.375 | 0.03125 | 0.00000 | 0.03125 |
| 0.500 | 0.00000 | 0.00000 | 0.00000 |
| -0.375 | 0.03125 | 0.00000 | 0.03125 |
| -0.250 | 0.00000 | 0.06250 | 0.00000 |
| -0.125 | 0.56250 | 0.21875 | 0.34375 |
