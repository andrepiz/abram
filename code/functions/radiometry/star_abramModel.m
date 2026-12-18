function rend = star_abramModel(distance, radius, sp_or_temp, rend)
%STAR_ABRAMMODEL Create an ABRAM model of a Star given its distance, radius
%and spectrum (or temperature if modeled as a black-body).
%
% ABRAM Star Model:
% The light of the star is fully reflected by a disk placed at a distance 
% equal to the light radius. The disk is at zero phase angle and it has an 
% area reflection model to simulate the Lambertian isotropic emission.

if ~exist("rend", "var")
    rend = abram.render(false);
else           
    % re-using camera
    camera = rend.camera;
    rend = abram.render(false);
    rend.camera = camera;
end
rend.setting.general.verbose = false; % no need for verbosity
rend.setting.discretization.method = 'fixed';
rend.setting.discretization.np = 1e3;
rend.setting.reconstruction.granularity = 1;

if isscalar(sp_or_temp)
    rend.light.temperature = sp_or_temp;
    rend.light.type = 'bb';
elseif isstruct(sp_or_temp)
    rend.light.L = abram.spectrum(sp_or_temp);
    rend.light.type = 'spectrum';
elseif isa(sp_or_temp, 'abram.spectrum')
    rend.L = sp_or_temp;
    rend.light.type = 'spectrum';
else
    error('Please input a light spectrum or a temperature')
end

% The light is modeled as a disk with given radius and unit geometric albedo so it reflect all the light and act like a disk emitter
rend.body.radius = radius;
rend.body.albedo = 1;
rend.body.albedo_type = 'geometric';
rend.body.radiometry.model = 'area'; % Light emitted like a disk

% Light radius has to be much larger than body radius otherwise light rays bend. 
% Total signal does not change as long the light radius stays equal to d_body2light.
rend.light.radius = 1e15; 
rend.scene.d_body2light = 1e15;

% Zero phase as the light from star completely reflected (body acts like a emitter)
rend.scene.phase_angle = 0;              
rend.scene.d_body2cam = distance; 
end

