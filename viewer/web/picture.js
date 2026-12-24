// Draws points with WebGL.

const VERTEX_SHADER = `
  attribute vec3 position;
  attribute vec3 color;
  uniform mat4 matrix;
  uniform vec3 size; // at the distance 1, least, greatest
  varying vec3 shade;
  void main() {
    gl_Position = matrix * vec4(position, 1.0);
    gl_PointSize = clamp(size.x / gl_Position.w, size.y, size.z);
    shade = color;
  }`;
const FRAGMENT_SHADER = `
  precision mediump float;
  varying vec3 shade;
  void main() { gl_FragColor = vec4(shade, 1.0); }`;

// Bytes per point; the position comes first.
const POINT = 24;

export class Picture {
  constructor(canvas) {
    this.canvas = canvas;
    this.gl = canvas.getContext("webgl", { alpha: false });
    if (!this.gl) return;
    this.start();
    // a browser takes the graphics card away now and then, mostly on phones
    canvas.addEventListener("webglcontextlost", (event) => event.preventDefault());
    canvas.addEventListener("webglcontextrestored", () => {
      this.start();
      if (!this.last) return; // nothing has been drawn yet
      this.setPoints(this.points);
      this.setColors(this.colors);
      this.draw(...this.last);
    });
  }

  start() {
    const gl = this.gl;
    const program = gl.createProgram();
    for (const [kind, source] of [
      [gl.VERTEX_SHADER, VERTEX_SHADER],
      [gl.FRAGMENT_SHADER, FRAGMENT_SHADER],
    ]) {
      const shader = gl.createShader(kind);
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      gl.attachShader(program, shader);
    }
    gl.linkProgram(program);
    gl.useProgram(program);
    this.matrix = gl.getUniformLocation(program, "matrix");
    this.size = gl.getUniformLocation(program, "size");
    this.position = this.attribute(program, "position");
    this.color = this.attribute(program, "color");
    gl.enable(gl.DEPTH_TEST);
    gl.clearColor(0x20 / 255, 0x23 / 255, 0x26 / 255, 1);
  }

  attribute(program, name) {
    const place = this.gl.getAttribLocation(program, name);
    this.gl.enableVertexAttribArray(place);
    return { place, buffer: this.gl.createBuffer() };
  }

  fill({ place, buffer }, bytes, ...layout) {
    const gl = this.gl;
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    gl.bufferData(gl.ARRAY_BUFFER, bytes, gl.STATIC_DRAW);
    gl.vertexAttribPointer(place, 3, ...layout, 0);
  }

  setPoints(points) {
    this.points = points;
    this.fill(this.position, points, this.gl.FLOAT, false, POINT);
  }

  setColors(colors) {
    this.colors = colors;
    this.fill(this.color, colors, this.gl.UNSIGNED_BYTE, true, 4);
  }

  // `density` is the number of pixels of the screen per pixel of the style sheet
  draw(matrix, size, density) {
    this.last = [matrix, size, density];
    const gl = this.gl;
    gl.viewport(0, 0, this.canvas.width, this.canvas.height);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.uniformMatrix4fv(this.matrix, false, matrix);
    gl.uniform3f(this.size, size * density, 1.5 * density, 12 * density);
    gl.drawArrays(gl.POINTS, 0, this.points.length / POINT);
  }
}
