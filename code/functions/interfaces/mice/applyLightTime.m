function [pos_body2light_IAU, pos_body2cam_IAU, q_IAU2CAM, ...
          tBody, tauBodyCam, tLight, tauBodyLight] = ...
    applyLightTime(tCam, pos_ref2cam_tCam, q_REF2CAM_tCam, ...
                   idSpiceBody, idSpiceBodyFrame, filename_metakernel, ...
                   idSpiceRef, idSpiceRefFrame, maxIterations, ...
                   tolerance, idSpiceLight)
%APPLYLIGHTTIME Apply target-to-camera light-time correction.
%   [POS_BODY2LIGHT_IAU, POS_BODY2CAM_IAU, Q_IAU2CAM] = APPLYLIGHTTIME( ...
%       TR, POS_ORIGIN2CAM_R, Q_ECI2CAM_R, IDSPICEBODY, ...
%       IDSPICEBODYFRAME, FILENAME_METAKERNEL)
%   computes ABRAM scene inputs for photons received at TR.
%
%   TR is ephemeris time in seconds past J2000. POS_ORIGIN2CAM_R and
%   Q_ECI2CAM_R are the camera position and attitude at reception time.
%   By default, POS_ORIGIN2CAM_R is interpreted as Sun-relative. The
%   function internally converts it to a fixed SSB/J2000 frame before
%   solving the retarded geometry. The target state is evaluated at the
%   retarded emission time TE = TR - TAU.
%
%   Optional inputs:
%       IDSPICEORIGIN       origin of POS_ORIGIN2CAM_R (default 'SUN')
%       IDSPICEORIGINFRAME  inertial frame (default 'J2000')
%       MAXITERATIONS       fixed-point iterations (default 5)
%       TOLERANCE           convergence tolerance on TAU [s] (default 1e-9)
%       IDSPICELIGHT        light-source body (default 'SUN')
%
%   The optional outputs return the target emission epoch TE, target-camera
%   light time TAU, source emission epoch TS, and source-target light time
%   TAULIGHT. Positions must be in metres, and POS_ORIGIN2CAM_R must use the
%   same inertial origin as the SPICE states.
%
%   The target state is evaluated at TE = TR - TAU. The light-source state
%   is evaluated at TS = TE - TAULIGHT, so POS_BODY2LIGHT_IAU represents the
%   direction of light actually arriving at the target at TE. SPICE
%   light-time correction is set to 'NONE' because both delays are solved
%   explicitly.

if nargin < 7 || isempty(idSpiceRef)
    idSpiceRef = 'SUN';
end
if nargin < 8 || isempty(idSpiceRefFrame)
    idSpiceRefFrame = 'J2000';
end
if nargin < 9 || isempty(maxIterations)
    maxIterations = 5;
end
if nargin < 10 || isempty(tolerance)
    tolerance = 1e-9;
end
if nargin < 11 || isempty(idSpiceLight)
    idSpiceLight = 'SUN';
end

if ~isnumeric(tCam) || ~isreal(tCam) || any(~isfinite(tCam(:))) || isempty(tCam)
    error('applyLightTime:input', 'tR must be a finite numeric ET vector.')
end
if ~isnumeric(pos_ref2cam_tCam) || ~isreal(pos_ref2cam_tCam) || ...
        size(pos_ref2cam_tCam, 1) ~= 3 || any(~isfinite(pos_ref2cam_tCam(:)))
    error('applyLightTime:input', ...
        'pos_ref2cam_R must be a finite 3-by-N position array.')
end
if ~isnumeric(q_REF2CAM_tCam) || ~isreal(q_REF2CAM_tCam) || ...
        size(q_REF2CAM_tCam, 1) ~= 4 || any(~isfinite(q_REF2CAM_tCam(:)))
    error('applyLightTime:input', ...
        'q_REF2CAM_R must be a finite 4-by-N quaternion array.')
end
if ~isscalar(maxIterations) || ~isnumeric(maxIterations) || ...
        maxIterations < 1 || maxIterations ~= floor(maxIterations)
    error('applyLightTime:input', ...
        'maxIterations must be a positive integer.')
end
if ~isscalar(tolerance) || ~isnumeric(tolerance) || ...
        ~isfinite(tolerance) || tolerance <= 0
    error('applyLightTime:input', ...
        'tolerance must be a finite positive scalar.')
end

tCam = reshape(tCam, 1, []);
nTimes = numel(tCam);

% Allow one camera state to be reused for several epochs.
if size(pos_ref2cam_tCam, 2) == 1 && nTimes > 1
    pos_ref2cam_tCam = repmat(pos_ref2cam_tCam, 1, nTimes);
elseif size(pos_ref2cam_tCam, 2) ~= nTimes
    error('applyLightTime:input', ...
        'pos_ref2cam_R must have one column per reception epoch.')
end

if size(q_REF2CAM_tCam, 2) == 1 && nTimes > 1
    q_REF2CAM_tCam = repmat(q_REF2CAM_tCam, 1, nTimes);
elseif size(q_REF2CAM_tCam, 2) ~= nTimes
    error('applyLightTime:input', ...
        'q_ECI2CAM_R must have one quaternion per reception epoch.')
end

if any(vecnorm(q_REF2CAM_tCam, 2, 1) == 0)
    error('applyLightTime:input', 'q_ECI2CAM_R contains a zero quaternion.')
end
q_REF2CAM_tCam = vecnormalize(q_REF2CAM_tCam);

if isempty(which('mice_home.m'))
    error('applyLightTime:mice', ...
        'MICE not found. Please install MICE from https://github.com/andrepiz/mice')
else
    addpath(genpath(mice_home()))
end

c = 299792458; % [m/s]
idSpiceSSB = 'SSB';

% Convert the reception-time camera state from its input origin to a fixed
% inertial origin. This is essential when the input origin is the Sun:
% the Sun has a different SSB position at tR, tE, and tS.
pos_ssb2ref_tCam = extract_position_bodies_kernel( ...
    tCam, idSpiceRef, filename_metakernel, 'NONE', ...
    idSpiceSSB, idSpiceRefFrame);
pos_ssb2cam_tCam = pos_ssb2ref_tCam + pos_ref2cam_tCam;

% Initial light-time estimate using the target state at reception time.
pos_ssb2body_tCam = extract_position_bodies_kernel( ...
    tCam, idSpiceBody, filename_metakernel, 'NONE', ...
    idSpiceSSB, idSpiceRefFrame);

tauBodyCam = vecnorm(pos_ssb2cam_tCam - pos_ssb2body_tCam, 2, 1)/c;

% Solve tau = norm(r_cam(tR) - r_body(tR - tau))/c.
for ix = 1:maxIterations
    tBody = tCam - tauBodyCam;

    pos_ssb2body_tBody = extract_position_bodies_kernel( ...
        tBody, idSpiceBody, filename_metakernel, 'NONE', ...
        idSpiceSSB, idSpiceRefFrame);

    tauNew = vecnorm(pos_ssb2cam_tCam - pos_ssb2body_tBody, 2, 1)/c;

    if max(abs(tauNew - tauBodyCam)) <= tolerance
        tauBodyCam = tauNew;
        break
    end

    tauBodyCam = tauNew;
end

% Re-evaluate the target state at the final emission epoch.
tBody = tCam - tauBodyCam;
pos_ssb2body_tBody = extract_position_bodies_kernel( ...
    tBody, idSpiceBody, filename_metakernel, 'NONE', ...
    idSpiceSSB, idSpiceRefFrame);

q_REF2IAU_tBody = extract_orientation_bodies_kernel( ...
    tBody, idSpiceBodyFrame, filename_metakernel, idSpiceRefFrame);

% Solve the source-to-target light time. The source position must be
% evaluated at the time the photons left the source, not at the target
% emission time.
pos_ssb2light_tBody = extract_position_bodies_kernel( ...
    tBody, idSpiceLight, filename_metakernel, 'NONE', ...
    idSpiceSSB, idSpiceRefFrame);

tauBodyLight = vecnorm(pos_ssb2body_tBody - pos_ssb2light_tBody, 2, 1)/c;

for ix = 1:maxIterations
    tLight = tBody - tauBodyLight;

    pos_ssb2light_tLight = extract_position_bodies_kernel( ...
        tLight, idSpiceLight, filename_metakernel, 'NONE', ...
        idSpiceSSB, idSpiceRefFrame);

    tauLightNew = vecnorm(pos_ssb2body_tBody - pos_ssb2light_tLight, 2, 1)/c;

    if max(abs(tauLightNew - tauBodyLight)) <= tolerance
        tauBodyLight = tauLightNew;
        break
    end

    tauBodyLight = tauLightNew;
end

tLight = tBody - tauBodyLight;
pos_ssb2light_tLight = extract_position_bodies_kernel( ...
    tLight, idSpiceLight, filename_metakernel, 'NONE', ...
    idSpiceSSB, idSpiceRefFrame);

[pos_body2light_IAU, pos_body2cam_IAU, q_IAU2CAM] = eci2iau( ...
    pos_ssb2light_tLight, pos_ssb2cam_tCam, q_REF2CAM_tCam, ...
    pos_ssb2body_tBody, q_REF2IAU_tBody);

end
