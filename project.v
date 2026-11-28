module project(
    input clk50, input reset_sw,
    input key_right_n, input key_down_n,
    input key_left_n, input key_up_n,
    output [7:0] vga_r, output [7:0] vga_g,
    output [7:0] vga_b,
    output vga_hs, output vga_vs, output vga_clk,
    output vga_blank_n, output vga_sync_n,
    output [6:0] score_ones, output [6:0] score_tens,
    output [27:0] hex_unused,
    output [9:0] leds
);
    wire reset;
    reg started;

    wire [3:0] press, cx, cy, fx, fy;
    wire [9:0] px, py;
    wire frame_tick, move_tick, body_here, head_here;
    wire [7:0] score, length;
    wire [1:0] state, direction;
    wire waiting;
    wire core_paused;
    assign waiting = !started;
    assign core_paused = waiting && !(|press);
    reset_sync rst(clk50, reset_sw, reset);
    input_filter br(clk50, reset, key_right_n, press[0]);
    input_filter bd(clk50, reset, key_down_n, press[1]);
    input_filter bl(clk50, reset, key_left_n, press[2]);
    input_filter bu(clk50, reset, key_up_n, press[3]);
    always @(posedge clk50 or posedge reset) begin
        if(reset)
            started <= 1'b0;
        else if(|press)
            started <= 1'b1;
    end
    vga_timing video(
        clk50, reset, vga_clk, px, py,
        vga_hs, vga_vs, vga_blank_n, frame_tick
    );
    game_pacer pace(
        clk50, reset, frame_tick, waiting, 1'b0, move_tick
    );
    snake_core game(
        clk50, reset, move_tick, core_paused, press, cx, cy,
        body_here, head_here, fx, fy, score, length,
        state, direction
    );
    snake_renderer render(
        px, py, vga_blank_n, body_here, head_here,
        fx, fy, state, waiting, cx, cy, vga_r, vga_g, vga_b
    );
    score_display display(score, score_ones, score_tens);

    assign vga_sync_n = 1'b0;
    assign hex_unused = 28'hFFFFFFF;
    assign leds[0] = !reset && started && (state==0 || state==1);
    assign leds[1] = !reset && state==2;
    assign leds[2] = !reset && state==3;
    assign leds[4:3] = direction;
    assign leds[8:5] = 4'b0000;
    assign leds[9] = reset_sw;
endmodule

module input_filter #(parameter STABLE_CYCLES=250000)(
    input clk,
    input reset,
    input key_n,
    output reg press
);
    reg meta, synced, stable;
    reg [31:0] count;
    always @(posedge clk or posedge reset) begin
        if(reset) begin
            meta <= 1;
            synced <= 1;
            stable <= 1;
            count <= 0;
            press <= 0;
        end else begin
            meta <= key_n;
            synced <= meta;
            press <= 0;
            if(synced == stable) begin
                count <= 0;
            end else if(count == STABLE_CYCLES-1) begin
                stable <= synced;
                count <= 0;
                if(!synced)
                    press <= 1;
            end else begin
                count <= count + 1'b1;
            end
        end
    end
endmodule

// Reset immediately; release reset on the clock.
module reset_sync(
    input clk,
    input reset_switch,
    output reset
);
    reg [1:0] pipe;
    always @(posedge clk or posedge reset_switch) begin
        if(reset_switch)
            pipe <= 2'b11;
        else
            pipe <= {pipe[0], 1'b0};
    end
    assign reset = pipe[1];
endmodule

// Making a snake
module snake_core(
    input clk, input reset,
    input move_tick, input paused,
    input [3:0] turn_pulse,
    input [3:0] draw_x, input [3:0] draw_y,
    output reg draw_body,
    output draw_head,
    output [3:0] food_x, output [3:0] food_y,
    output reg [7:0] score,
    output reg [7:0] length,
    output [1:0] game_state,
    output [1:0] direction_out
);
    localparam RUN=2'd0, FOOD=2'd1, OVER=2'd2, WIN=2'd3;
    reg [1:0] state, direction, pending_dir;
    reg pending;
    reg [3:0] body_x [0:191];
    reg [3:0] body_y [0:191];
    reg [7:0] food_cell, candidate, lfsr;
    reg [1:0] request_dir, step_dir;
    reg request_valid, wall, collision, eating, occupied;
    reg [3:0] next_x, next_y;
    integer i, j, k, n;
    assign game_state = state;
    assign direction_out = direction;
    assign food_x = food_cell[3:0];
    assign food_y = food_cell[7:4];
    assign draw_head =
        draw_x == body_x[0] && draw_y == body_y[0];
    // Directions: 0 right, 1 down, 2 left, 3 up.
    // Reject a turn directly opposite to the current direction.
    function valid_turn;
        input [1:0] current_dir, requested_dir;
        begin
            case(current_dir)
                2'd0: valid_turn = (requested_dir != 2'd2);
                2'd1: valid_turn = (requested_dir != 2'd3);
                2'd2: valid_turn = (requested_dir != 2'd0);
                2'd3: valid_turn = (requested_dir != 2'd1);
                default: valid_turn = 1'b0;
            endcase
        end
    endfunction
    always @(*) begin
        request_valid = 0;
        request_dir = direction;
        if(turn_pulse[0] && valid_turn(direction, 2'd0)) begin
            request_valid = 1;
            request_dir = 0;
        end else if(turn_pulse[1] && valid_turn(direction, 2'd1)) begin
            request_valid = 1;
            request_dir = 1;
        end else if(turn_pulse[2] && valid_turn(direction, 2'd2)) begin
            request_valid = 1;
            request_dir = 2;
        end else if(turn_pulse[3] && valid_turn(direction, 2'd3)) begin
            request_valid = 1;
            request_dir = 3;
        end
        step_dir = direction;
        if(pending)
            step_dir = pending_dir;
        else if(request_valid)
            step_dir = request_dir;
        next_x = body_x[0];
        next_y = body_y[0];
        wall = 0;
        case(step_dir)
            0: begin
                wall = (body_x[0] == 15);
                next_x = body_x[0] + 1'b1;
            end

            1: begin
                wall = (body_y[0] == 11);
                next_y = body_y[0] + 1'b1;
            end
            2: begin
                wall = (body_x[0] == 0);
                next_x = body_x[0] - 1'b1;
            end
            3: begin
                wall = (body_y[0] == 0);
                next_y = body_y[0] - 1'b1;
            end
        endcase
        eating = next_x == food_x && next_y == food_y;
        collision = 0;
        for(i=0; i<192; i=i+1) begin
            if(i<length && (eating || i<length-1)) begin
                if(next_x==body_x[i] && next_y==body_y[i])
                    collision = 1;
            end
        end
    end
    always @(*) begin
        occupied = 0;
        for(j=0; j<192; j=j+1) begin
            if(j<length &&
               body_x[j]==candidate[3:0] &&
               body_y[j]==candidate[7:4])
                occupied = 1;
        end
        draw_body = 0;
        for(k=0; k<192; k=k+1) begin
            if(k<length &&
               body_x[k]==draw_x &&
               body_y[k]==draw_y)
                draw_body = 1;
        end
    end

    always @(posedge clk or posedge reset) begin
        if(reset) begin
            state <= RUN;
            direction <= 0;
            pending_dir <= 0;
            pending <= 0;
            length <= 3;
            score <= 0;
            food_cell <= 8'h68;
            candidate <= 0;
            lfsr <= 8'hA5;
            for(n=0; n<192; n=n+1) begin
                body_x[n] <= 0;
                body_y[n] <= 0;
            end
            body_x[0] <= 4;
            body_y[0] <= 6;
            body_x[1] <= 3;
            body_y[1] <= 6;
            body_x[2] <= 2;
            body_y[2] <= 6;
        end else begin
            lfsr <= {
                lfsr[6:0],
                lfsr[7]^lfsr[5]^lfsr[4]^lfsr[3]
            };
            if(state==RUN && !paused) begin
                if(move_tick) begin
                    pending <= 0;
                    if(wall || collision) begin
                        state <= OVER;
                    end else begin
                        direction <= step_dir;
                        for(n=191; n>0; n=n-1) begin
                            if(n<length || (eating && n==length)) begin
                                body_x[n] <= body_x[n-1];
                                body_y[n] <= body_y[n-1];
                            end
                        end
                        body_x[0] <= next_x;
                        body_y[0] <= next_y;
                        if(eating) begin
                            length <= length + 1'b1;
                            score <= score + 1'b1;

                            if(score==98 || length==191) begin
                                state <= WIN;
                            end else begin
                                state <= FOOD;
                                if(lfsr >= 192)
                                    candidate <= lfsr - 8'd192;
                                else
                                    candidate <= lfsr;
                            end
                        end
                    end
                end else if(!pending &&
                            request_valid &&
                            request_dir!=direction) begin
                    pending <= 1;
                    pending_dir <= request_dir;
                end
            end else if(state==FOOD) begin
                if(!occupied) begin
                    food_cell <= candidate;
                    state <= RUN;
                end else if(candidate==191) begin
                    candidate <= 0;
                end else begin
                    candidate <= candidate + 1'b1;
                end
            end
        end
    end
endmodule

// Convert grid cells to 32-pixel squares.
module snake_renderer(
    input [9:0] x, input [9:0] y,
    input active,
    input body_here, input head_here,
    input [3:0] food_x, input [3:0] food_y,
    input [1:0] state,
    input paused,
    output [3:0] cell_x, output [3:0] cell_y,
    output reg [7:0] red,
    output reg [7:0] green,
    output reg [7:0] blue
);
    wire [9:0] gx = x - 10'd64;
    wire [9:0] gy = y - 10'd48;
    wire inside = (x>=64 && x<576 && y>=48 && y<432);
    wire border = (x>=60 && x<580 && y>=44 && y<436) && !inside;
    wire inset = gx[4:0]>=2 && gx[4:0]<=29 &&
                 gy[4:0]>=2 && gy[4:0]<=29;
    assign cell_x = gx[8:5];
    assign cell_y = gy[8:5];

    always @(*) begin
        red = 0;
        green = 0;
        blue = 0;
        if(active) begin
            red = 8'h08;
            green = 8'h0E;
            blue = 8'h18;
            if(border) begin
                if(state==2) begin
                    red=255; green=40; blue=40;
                end else if(state==3) begin
                    red=255; green=210; blue=0;
                end else if(paused) begin
                    red=255; green=160; blue=0;
                end else begin
                    red=40; green=130; blue=190;
                end
            end
            if(inside) begin
                red=12; green=24; blue=32;

                if(gx[4:0]==0 || gy[4:0]==0) begin
                    red=24; green=40; blue=48;
                end
                if(inset) begin
                    if(body_here) begin
                        if(head_here) begin
                            red=80; green=255; blue=220;
                        end else begin
                            red=35; green=175; blue=75;
                        end
                    end else if(cell_x==food_x &&
                                cell_y==food_y &&
                                state!=1 && state!=3) begin
                        red=255; green=70; blue=100;
                    end
                end
            end
        end
    end
endmodule


// VGA display
module vga_timing(
    input clk50,
    input reset,
    output reg pixel_clock,
    output reg [9:0] x,
    output reg [9:0] y,
    output hsync_n,
    output vsync_n,
    output active,
    output frame_tick
);
    always @(posedge clk50 or posedge reset) begin
        if(reset) begin
            pixel_clock <= 0;
            x <= 0;
            y <= 0;
        end else begin
            pixel_clock <= ~pixel_clock;

            if(pixel_clock) begin
                if(x==799) begin
                    x <= 0;
                    if(y==524)
                        y <= 0;
                    else
                        y <= y + 1'b1;
                end else begin
                    x <= x + 1'b1;
                end
            end
        end
    end
    assign active = (x<640 && y<480);
    assign hsync_n = !(x>=656 && x<752);
    assign vsync_n = !(y>=490 && y<492);
    assign frame_tick = pixel_clock && x==0 && y==480;
endmodule

// One step every 30 frames: about two cells per second.
module game_pacer(
    input clk,
    input reset,
    input frame_tick,
    input paused,
    input fast,
    output move_tick
);
    reg [4:0] frames;
    wire [4:0] limit;
    assign limit = fast ? 5'd19 : 5'd29;
    assign move_tick = frame_tick && !paused && frames>=limit;
    always @(posedge clk or posedge reset) begin
        if(reset)
            frames <= 0;
        else if(paused)
            frames <= 0;
        else if(frame_tick) begin
            if(frames>=limit)
                frames <= 0;
            else
                frames <= frames + 1'b1;
        end
    end
endmodule


// Active-low seven-segment patterns: gfedcba.
module hex_digit(
    input [3:0] digit,
    output reg [6:0] segments
);
    always @(*) begin
        case(digit)
            0: segments=7'b1000000;
            1: segments=7'b1111001;
            2: segments=7'b0100100;
            3: segments=7'b0110000;
            4: segments=7'b0011001;
            5: segments=7'b0010010;
            6: segments=7'b0000010;
            7: segments=7'b1111000;
            8: segments=7'b0000000;
            9: segments=7'b0010000;
            default: segments=7'b1111111;
        endcase
    end
endmodule

// Split the decimal score into tens and ones.
module score_display(
    input [7:0] score,
    output [6:0] ones,
    output [6:0] tens
);
    wire [3:0] d0 = score % 10;
    wire [3:0] d1 = (score / 10) % 10;

    hex_digit u0(d0, ones);
    hex_digit u1(d1, tens);
endmodule
