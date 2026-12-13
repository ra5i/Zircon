const VS = "attribute vec2 p;varying vec2 v;void main(){v=p*.5+.5;gl_Position=vec4(p,0.,1.);}";
const FS = `precision highp float;
varying vec2 v;
uniform sampler2D tex;
uniform vec2 res;
uniform float px,lift,clear;
uniform vec4 a;
float sb(vec2 p, vec4 s){float r=min(s.z,s.w);vec2 q=abs(p-s.xy)-s.zw+r;return length(max(q,0.))+min(max(q.x,q.y),0.)-r;}
float map(vec2 p){return sb(p,a);}
vec3 at(vec2 p){return texture2D(tex,p/res).rgb;}
void main(){
  vec2 p=vec2(v.x,1.-v.y)*res;
  float d=map(p);
  vec3 col=at(p);
  float edge=smoothstep(0.,7.*px,min(min(p.x,res.x-p.x),min(p.y,res.y-p.y)));
  col*=1.-.16*lift*edge*exp(-max(map(p-vec2(0.,4.*px)),0.)/(6.*px))*step(0.,d);
  if(d<1.){
    vec2 e=vec2(px,0.);
    vec2 n=normalize(vec2(map(p+e.xy)-map(p-e.xy),map(p+e.yx)-map(p-e.yx))+1e-5);
    float B=12.*px;
    float t=clamp(1.+d/B,0.,1.);
    float bend=(1.-sqrt(max(1.-t*t,0.)))*B*lift;
    vec2 q=a.xy+(p-a.xy)/(1.+.1*lift)-n*bend;
    vec2 ab=n*bend*.06;
    vec3 g=vec3(at(q-ab).r,at(q).g,at(q+ab).b);
    float light=dot(n,normalize(vec2(-.45,-.9)));
    float soft=smoothstep(-7.*px,0.,d);
    g+=soft*soft*(pow(max(light,0.),2.)*.2+pow(max(-light,0.),2.)*.12)*(.35+.65*lift);
    g+=.035*lift;
    col=mix(g,col,smoothstep(-px,px,d));
  }
  float on=mix(1.,(1.-smoothstep(-px,px,d))*smoothstep(0.,.25,lift),clear);
  gl_FragColor=vec4(col*on,on);
}`;

export function glass(cv: HTMLCanvasElement, hollow = false) {
  const gl = cv.getContext("webgl", { antialias: false, alpha: hollow, premultipliedAlpha: true, powerPreference: "low-power" });
  if (!gl) return null;
  const mk = (type: number, src: string) => {
    const s = gl.createShader(type)!;
    gl.shaderSource(s, src);
    gl.compileShader(s);
    return s;
  };
  const pg = gl.createProgram()!;
  gl.attachShader(pg, mk(gl.VERTEX_SHADER, VS));
  gl.attachShader(pg, mk(gl.FRAGMENT_SHADER, FS));
  gl.linkProgram(pg);
  if (!gl.getProgramParameter(pg, gl.LINK_STATUS)) return null;
  gl.useProgram(pg);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const loc = gl.getAttribLocation(pg, "p");
  gl.enableVertexAttribArray(loc);
  gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
  gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
  for (const [n, val] of [[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR]])
    gl.texParameteri(gl.TEXTURE_2D, n, val);
  const u = (n: string) => gl.getUniformLocation(pg, n);
  const res = u("res"), px = u("px"), lift = u("lift"), a = u("a");
  gl.uniform1f(u("clear"), hollow ? 1 : 0);
  return (scene: HTMLCanvasElement, one: number[], up: number, dpr: number) => {
    gl.viewport(0, 0, cv.width, cv.height);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, scene);
    gl.uniform2f(res, cv.width, cv.height);
    gl.uniform1f(px, dpr);
    gl.uniform1f(lift, up);
    gl.uniform4fv(a, one);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };
}
