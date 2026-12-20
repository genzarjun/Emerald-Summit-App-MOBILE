// Snow behind the Home screen (lib/widgets/holiday_snow.dart loads this).
// three.min.js is a trimmed three.js build (MIT, see THREE_LICENSE).
//
// Flakes sit at different depths in front of the camera. All motion runs in
// the vertex shader from a few uniforms, so a frame costs almost nothing:
// each flake falls at its own speed, sways on its own rhythm, tumbles a
// little, and rides a slow wind that gusts and eases. Flakes are small and
// faint and drift down slowly; near ones are a little larger and softer.
//
// Flutter calls window.snow.setDark(bool), .pause() and .resume().
(function () {
  'use strict';
  var THREE = window.THREE;
  var canvas = document.getElementById('snow');
  var renderer;
  try {
    renderer = new THREE.WebGLRenderer({
      canvas: canvas,
      alpha: true,
      antialias: false,
      powerPreference: 'low-power',
    });
  } catch (e) {
    return; // No WebGL: no snow, nothing else breaks.
  }
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.setClearColor(0x000000, 0);

  var FOV = 55;
  var NEAR_Z = 3.5;
  var FAR_Z = 20;
  var COUNT = 200;

  var scene = new THREE.Scene();
  var camera = new THREE.PerspectiveCamera(FOV, 1, 0.1, 100);

  // Per flake: x and y as a fraction of the view at its depth (-1..1), its
  // depth, size, fall speed, sway phase, sway speed and tumble.
  var start = new Float32Array(COUNT * 3);
  var look = new Float32Array(COUNT * 4);
  var rand = mulberry32(20261219);
  for (var i = 0; i < COUNT; i++) {
    // More flakes far away than near, like a real snowfall.
    var depth = NEAR_Z + Math.pow(rand(), 0.7) * (FAR_Z - NEAR_Z);
    start[i * 3] = rand() * 2 - 1;
    start[i * 3 + 1] = rand() * 2 - 1;
    start[i * 3 + 2] = -depth;
    look[i * 4] = 0.012 + Math.pow(rand(), 2.6) * 0.022; // size, world units
    look[i * 4 + 1] = 0.1 + rand() * 0.16; // fall, world units a second
    look[i * 4 + 2] = rand() * Math.PI * 2; // sway phase
    look[i * 4 + 3] = 0.18 + rand() * 0.3; // sway speed
  }
  var geometry = new THREE.BufferGeometry();
  geometry.setAttribute('position', new THREE.BufferAttribute(start, 3));
  geometry.setAttribute('look', new THREE.BufferAttribute(look, 4));

  var uniforms = {
    uTime: { value: 0 },
    uWind: { value: 0 },
    uTanHalf: { value: Math.tan((FOV * Math.PI) / 360) },
    uAspect: { value: 1 },
    uViewH: { value: 800 },
    uColor: { value: new THREE.Color(1, 1, 1) },
    uAlpha: { value: 0.9 },
  };

  var material = new THREE.ShaderMaterial({
    uniforms: uniforms,
    transparent: true,
    depthWrite: false,
    depthTest: false,
    blending: THREE.NormalBlending,
    vertexShader: [
      'attribute vec4 look;',
      'uniform float uTime, uWind, uTanHalf, uAspect, uViewH;',
      'varying float vFade;',
      'varying float vSoft;',
      'void main() {',
      '  float z = -position.z;',
      '  float halfH = uTanHalf * z * 1.08;',
      '  float halfW = halfH * uAspect + 0.4;',
      '  float y = position.y * halfH - uTime * look.y;',
      '  y = mod(y + halfH, 2.0 * halfH) - halfH;',
      '  float sway = sin(uTime * look.w + look.z) * (0.1 + look.x * 3.0)',
      '            + sin(uTime * look.w * 2.3 + look.z * 1.7) * 0.03;',
      '  float x = position.x * halfW + sway + uWind * (0.7 + look.y * 1.5);',
      '  x = mod(x + halfW, 2.0 * halfW) - halfW;',
      '  vec4 mv = modelViewMatrix * vec4(x, y, position.z, 1.0);',
      '  gl_Position = projectionMatrix * mv;',
      '  gl_PointSize = max(2.0, look.x * uViewH / (2.0 * uTanHalf * z));',
      '  float d = (z - ' + NEAR_Z.toFixed(1) + ') / ' + (FAR_Z - NEAR_Z).toFixed(1) + ';',
      // Far: faint. Near: soft edges, like a flake slightly out of focus.
      '  vFade = mix(1.0, 0.4, d);',
      '  vSoft = mix(0.42, 0.12, clamp(d * 2.0, 0.0, 1.0));',
      '}',
    ].join('\n'),
    fragmentShader: [
      'uniform vec3 uColor;',
      'uniform float uAlpha;',
      'varying float vFade;',
      'varying float vSoft;',
      'void main() {',
      '  float r = length(gl_PointCoord - 0.5) * 2.0;',
      '  float a = 1.0 - smoothstep(1.0 - vSoft - 0.15, 1.0, r);',
      '  a *= 0.82 + 0.18 * (1.0 - r);',
      '  if (a < 0.01) discard;',
      '  gl_FragColor = vec4(uColor, a * vFade * uAlpha);',
      '}',
    ].join('\n'),
  });
  scene.add(new THREE.Points(geometry, material));

  function resize() {
    var w = window.innerWidth || 1;
    var h = window.innerHeight || 1;
    renderer.setSize(w, h, false);
    camera.aspect = w / h;
    camera.updateProjectionMatrix();
    uniforms.uAspect.value = w / h;
    uniforms.uViewH.value = h * renderer.getPixelRatio();
  }
  window.addEventListener('resize', resize);
  resize();

  var running = true;
  var last = 0;
  var time = 0;
  var drift = 0;
  var raf = 0;

  function frame(now) {
    raf = requestAnimationFrame(frame);
    var dt = last ? Math.min((now - last) / 1000, 0.05) : 0;
    last = now;
    time += dt;
    // A light breeze that gusts and eases, never steady.
    var wind = 0.03 + 0.07 * Math.sin(time * 0.05) + 0.03 * Math.sin(time * 0.17 + 1.3);
    drift += wind * dt;
    uniforms.uTime.value = time;
    uniforms.uWind.value = drift;
    renderer.render(scene, camera);
  }
  raf = requestAnimationFrame(frame);

  window.snow = {
    setDark: function (dark) {
      if (dark) {
        uniforms.uColor.value.setRGB(1, 1, 1);
        uniforms.uAlpha.value = 0.6;
      } else {
        // White flakes vanish on a light page; a cool grey-blue reads as
        // snow without shouting.
        uniforms.uColor.value.setRGB(0.55, 0.64, 0.75);
        uniforms.uAlpha.value = 0.5;
      }
    },
    pause: function () {
      if (!running) return;
      running = false;
      cancelAnimationFrame(raf);
    },
    resume: function () {
      if (running) return;
      running = true;
      last = 0;
      raf = requestAnimationFrame(frame);
    },
  };

  function mulberry32(a) {
    return function () {
      a |= 0;
      a = (a + 0x6d2b79f5) | 0;
      var t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }
})();
