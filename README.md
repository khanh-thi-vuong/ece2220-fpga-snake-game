# FPGA Snake Game — ECE 2220

A Snake game implemented in Verilog on the Terasic DE10-Standard
FPGA board for ECE 2220 — Digital Logic at the University of Manitoba.
dsa

## Hardware Demonstration

![Snake game running on the VGA monitor](images/gameplay.jpg)

The game runs on the DE10-Standard FPGA board and uses an external
VGA monitor. Four push buttons control the snake's direction.

## Features

- 640 × 480 VGA output with a 16 × 12 playing grid
- Four-button direction control with debouncing
- Direct reversal prevention
- Press-to-start operation after reset
- Approximately two movement steps per second
- Snake growth and score increment after collecting food
- Food placement outside the snake
- Wall and self-collision detection
- Two-digit score from 00 to 99
- Win condition at 99 points
- LED indicators for game status and direction

## Controls

| Control | Function |
|---|---|
| SW9 = 1 | Reset the game |
| SW9 = 0 | Release reset |
| KEY0 | Right |
| KEY1 | Down |
| KEY2 | Left |
| KEY3 | Up |

After releasing reset, wait for the monitor to display the game,
then press KEY0, KEY1, or KEY3 to start.

The snake initially faces right. KEY2 also starts the game, but
the immediate reverse direction is rejected.

## Score and Status Indicators

| Output | Meaning |
|---|---|
| HEX0 | Score ones digit |
| HEX1 | Score tens digit |
| LEDR0 | Running |
| LEDR1 | Lost |
| LEDR2 | Won |
| LEDR[4:3] | Direction: 00 right, 01 down, 10 left, 11 up |
| LEDR9 | Reset switch state |

The border is orange while waiting, blue during play,
red after a loss, and gold after a win.

## Repository Contents

| File or folder | Purpose |
|---|---|
| project.v | Complete Verilog source code |
| project.qpf | Quartus project file |
| project.qsf | FPGA configuration and pin assignments |
| docs/ | Project report |
| images/ | Hardware demonstration photo |

## Design Overview

All modules are included in `project.v`.

| Module | Responsibility |
|---|---|
| project | Connect all game components |
| input_filter | Synchronize and debounce button inputs |
| reset_sync | Control reset assertion and release |
| snake_core | Manage movement, food, collisions, and scoring |
| vga_timing | Generate pixel timing and VGA synchronization |
| game_pacer | Control the snake's movement speed |
| snake_renderer | Generate pixel colours |
| score_display | Separate the score into tens and ones |
| hex_digit | Decode digits for the seven-segment displays |

The game logic uses the 50 MHz system clock. A 25 MHz pixel clock
produces approximately 59.52 VGA frames per second. The snake moves
once every 30 frames, approximately 1.98 cells per second.

The game controller uses four states: RUN, FOOD, OVER, and WIN.
A separate start flag keeps the snake stationary until a button
is pressed after reset.

## Build and Run

### Requirements

- Terasic DE10-Standard FPGA board
- Intel Quartus Prime with support for the target device
- USB programming connection
- VGA monitor and cable
- Board power supply

### Instructions

1. Download or clone this repository.
2. Open `project.qpf` in Quartus.
3. Confirm that the top-level entity is `project`.
4. Retain the pin assignments in `project.qsf`.
5. Run a full compilation.
6. Open the Quartus Programmer and select the connected hardware.
7. Load the newly generated `.sof` file.
8. Enable Program/Configure and program the FPGA.
9. Connect the VGA monitor.
10. Set SW9 to 1, then return it to 0.
11. Wait for the display and press a direction button to start.

## Verification

The report includes a 1 µs top-level simulation used to examine
startup behaviour, reset outputs, and VGA clock generation.

This short simulation does not demonstrate snake movement, scoring,
or collision behaviour. Hardware gameplay is documented in
Appendix B of the report.

Further verification could include longer simulations and dedicated
tests for gameplay corner cases.

## Project Report

[View the project report](<docs/Snake Game Report – ECE 2220.pdf>)

The report covers requirements, architecture, pin assignments,
truth tables, Karnaugh maps, Boolean expressions, Verilog modules,
RTL diagrams, simulation, and hardware demonstration.

## References

- [Jjateen — Snake-Game-Verilog](https://github.com/Jjateen/Snake-Game-Verilog):
  reference for the original project concept and structure.
- Terasic Technologies: DE10-Standard User Manual.
