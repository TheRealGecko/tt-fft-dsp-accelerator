# Butterfly Unit Documentation
Performs complex addition/subtraction required for the FFT

## Inputs/Outputs
- **Inputs:**
    - `in_1_real`, `in_1_imag`: first complex operand
    - `in_2_real`, `in_2_imag`: second complex operand
    - `butterfly_phase`: controls which butterfly output phase is being generated
    - ``twiddle_swap``: controls whether the real and imaginary parts of the second operand are swapped
- **Outputs:**
    - `out_real`, `out_imag`: butterfly result

## Overall Workflow
1. Take 2 complex inputs:
    ```
    A = in_1_real + jin_1_imag
    B = in_2_real + jin_2_imag
    ```
2. Select the second operand based on `twiddle_swap`:
    - `twiddle_swap = 0` -> use `in_2_real` and `in_2_imag` normally
    - `twiddle_swap = 1` -> swap the real and imaginary components of the second operand
3. Determine whether the real and imaginary paths add or subtract using `butterfly_phase` and `twiddle_swap`:
    - ``sub_r = 1`` -> Re{A} - Re{B}
    - ``sub_r = 0`` -> Re{A} + Re{B}
    - ``sub_i = 1`` -> Im{A} - Im{B}
    - ``sub_i = 0`` -> Im{A} + Im{B}
    - The same adder hardware is reused for addition and subtraction by implementing:
    ```
    A - B = A + ~B + 1
    ```
4. Return result as ``out_real`` and ``out_imag``
