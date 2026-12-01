import * as THREE from '../vendor/three.module.min.js';

const container = document.getElementById('hero-scene');
const canvas = document.getElementById('hero-canvas');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
try {
  const renderer = new THREE.WebGLRenderer({ canvas, alpha: true, antialias: true, preserveDrawingBuffer: true });
  renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  const scene = new THREE.Scene();
  const camera = new THREE.OrthographicCamera(-8, 8, 4, -4, .1, 100);
  camera.position.set(0, 0, 15);
  scene.add(new THREE.AmbientLight(0xffffff, 2.1));
  const light = new THREE.DirectionalLight(0xffffff, 4.2);
  light.position.set(-4, 8, 10);
  scene.add(light);
  const group = new THREE.Group();
  scene.add(group);
  const shape = new THREE.Shape();
  const s = 1.18, r = .29;
  shape.moveTo(-s + r, -s);
  shape.lineTo(s - r, -s); shape.quadraticCurveTo(s, -s, s, -s + r);
  shape.lineTo(s, s - r); shape.quadraticCurveTo(s, s, s - r, s);
  shape.lineTo(-s + r, s); shape.quadraticCurveTo(-s, s, -s, s - r);
  shape.lineTo(-s, -s + r); shape.quadraticCurveTo(-s, -s, -s + r, -s);
  const tile = new THREE.Group();
  const body = new THREE.Mesh(
    new THREE.ExtrudeGeometry(shape, { depth: .24, bevelEnabled: true, bevelSegments: 5, steps: 1, bevelSize: .06, bevelThickness: .06, curveSegments: 18 }),
    new THREE.MeshStandardMaterial({ color: 0x17211e, metalness: .52, roughness: .30 })
  );
  tile.add(body);
  group.add(tile);

  // 4 deterministic lanes: AI Shield (:27890 emerald), Daily Proxy (cyan), Streaming (ocean blue), Domestic Direct (warm amber)
  const laneColors = [0x1f7a60, 0x0e93b5, 0x08769a, 0xb36c37];
  const tubeColors = [0x76b5a3, 0x8cc0ce, 0x9cb9c4, 0xc4b09e];
  const paths = [];
  const packets = [];
  [-1.15, -0.38, 0.38, 1.15].forEach((lane, index) => {
    const points = [
      new THREE.Vector3(-5.1, lane * .82, -.25),
      new THREE.Vector3(-2.7, lane * .82, -.25),
      new THREE.Vector3(-1.55, lane * .40, -.25),
      new THREE.Vector3(0, 0, -.25),
      new THREE.Vector3(2.05, lane * 1.12, -.25),
      new THREE.Vector3(4.85, lane * 1.12, -.25),
    ];
    const curve = new THREE.CatmullRomCurve3(points);
    paths.push(curve);
    const line = new THREE.Mesh(
      new THREE.TubeGeometry(curve, 90, index === 0 ? .015 : .012, 6, false),
      new THREE.MeshBasicMaterial({ color: tubeColors[index] })
    );
    group.add(line);
    const packet = new THREE.Mesh(
      new THREE.BoxGeometry(.17, .05, .04),
      new THREE.MeshBasicMaterial({ color: laneColors[index] })
    );
    group.add(packet);
    packets.push(packet);
  });

  let loaded = false, visible = true, frame = 0, previous = 0, lastTime = 0;
  let pointerX = 0, pointerY = 0;
  function render(time = lastTime) {
    lastTime = time;
    tile.rotation.set(.14 + pointerY * .05, -.21 + pointerX * .09, -.08);
    packets.forEach((packet, index) => {
      const progress = (time * .000078 + index / packets.length) % 1;
      packet.position.copy(paths[index].getPointAt(progress));
      packet.rotation.z = Math.atan2(paths[index].getTangentAt(progress).y, paths[index].getTangentAt(progress).x);
    });
    renderer.render(scene, camera);
    canvas.dataset.frames = String(++frame);
  }
  function resize() {
    const { width, height } = container.getBoundingClientRect();
    const mobile = width <= 680;
    const extent = 7.2;
    const aspect = width / height;
    camera.left = -extent * aspect / 2; camera.right = extent * aspect / 2;
    camera.top = extent / 2; camera.bottom = -extent / 2;
    camera.updateProjectionMatrix();
    renderer.setSize(width, height, false);
    if (mobile) {
      group.position.set(0, -2.25, 0);
      group.scale.setScalar(height < 500 ? .50 : .59);
    } else {
      group.position.set(extent * aspect * .26, -.05, 0);
      group.scale.setScalar(width < 1000 ? .72 : 1);
    }
    const captionA = container.querySelector('.scene-caption-a');
    const captionB = container.querySelector('.scene-caption-b');
    [captionA, captionB].forEach((caption, index) => {
      const vector = new THREE.Vector3(index ? 1.55 : -2.65, -1.78, 0);
      group.localToWorld(vector); vector.project(camera);
      caption.style.left = `${(vector.x + 1) / 2 * width}px`;
      caption.style.top = `${(-vector.y + 1) / 2 * height}px`;
    });
    render();
  }
  const texture = await new THREE.TextureLoader().loadAsync('/assets/mclash-icon.png');
  texture.colorSpace = THREE.SRGBColorSpace;
  const face = new THREE.Mesh(new THREE.PlaneGeometry(2.36, 2.36), new THREE.MeshBasicMaterial({ map: texture, transparent: true }));
  face.position.z = .31;
  tile.add(face);
  loaded = true;
  canvas.dataset.assetLoaded = 'true';
  resize();
  container.classList.add('scene-ready');
  canvas.dataset.ready = 'true';
  function tick(time) {
    requestAnimationFrame(tick);
    if (!loaded || !visible || document.hidden || reduced.matches || time - previous < 33) return;
    previous = time;
    render(time);
  }
  requestAnimationFrame(tick);
  new ResizeObserver(resize).observe(container);
  new IntersectionObserver(entries => { visible = entries[0].isIntersecting; }).observe(container);
  container.closest('.hero').addEventListener('pointermove', event => {
    if (reduced.matches || event.pointerType === 'touch') return;
    const bounds = container.getBoundingClientRect();
    pointerX = (event.clientX - bounds.left) / bounds.width - .5;
    pointerY = (event.clientY - bounds.top) / bounds.height - .5;
  }, { passive: true });
  reduced.addEventListener('change', () => render());
} catch (error) {
  canvas.dataset.fallback = 'true';
  console.warn('Mclash visual fallback:', error.message);
}
