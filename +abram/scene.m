classdef scene < abram.CRenderInput
    %SCENE Geometry of the scene. Container for the location and orientation
    %of the light, body and camera.

    properties
        phase_angle
        d_body2cam
        d_body2light
    end

    properties
        rpy_CAMI2CAM
        rpy_CSF2IAU
        pos_body2cam_IAU
        pos_body2light_IAU
        q_IAU2CAM
    end
    
    properties (Dependent)
        pos_body2cam_CSF
        pos_body2light_CSF
        dcm_CSF2CAM
        dcm_CSF2IAU
        dcm_CAM2IAU
    end

    properties (Dependent, Hidden)
        d_cam2body
        d_light2body
        pos_cam2body_CSF
        dir_body2cam_CSF
        dir_cam2body_CSF
        dir_cam2body_CAM
        pos_light2body_CSF
        dir_body2light_CSF
        dir_light2body_CSF
        dir_light2body_CAM
        dcm_CAMI2CAM
        dcm_CSF2CAMI
        ang_offpoint
        ang_offlight
        dir_body2light_IAU
        dir_body2cam_IAU
        sph_body2cam_IAU
        sph_body2light_IAU
    end

    properties (Constant, Hidden)
        dir_boresight_CAM = [0; 0; 1];
        dir_light_CSF = [1; 0; 0];
    end

    methods
        function obj = scene(in)
            %SCENE Construct a scene object by providing an inputs YML
            %file or a MATLAB struct. The default scene is the object at
            %1 km and the light at 150 million km.

            if nargin == 0
                % Missing inputs                
                warning('scene:io','Initializing object at 1 km and light at 150 million km as default scene')
                inputs.scene.phase_angle = 0;
                inputs.scene.d_body2cam = 1e3; 
                inputs.scene.d_body2light = 150e9;
            else
                % Load inputs
                switch class(in)
                    case {'char','string'}
                        if isfile(in)
                            inputs = yaml.ReadYaml(in);
                        else
                            error('scene:io','YML input file not found')
                        end
                    case {'struct'}
                        inputs = in;
                        if ~isfield(in, 'scene')
                            warning('scene:io','Initializing object at 1 km and light at 150 million km as default scene')
                            inputs.scene.phase_angle = 0;
                            inputs.scene.d_body2cam = 1e3; 
                            inputs.scene.d_body2light = 150e9;
                        end
                    otherwise 
                        error('scene:io','Plase provide input as either a YML filepath or a MATLAB struct')
                end
            end

            % Assign properties
            if isfield(inputs.scene,'phase_angle') && (isfield(inputs.scene,'d_body2cam') || isfield(inputs.scene,'distance_body2cam')) && (isfield(inputs.scene,'d_body2light') || isfield(inputs.scene,'distance_body2star'))
                % Classical ABRAM inputs
                obj.phase_angle = extract_struct(inputs.scene,'phase_angle');
                obj.d_body2cam = extract_struct(inputs.scene,{'d_body2cam','distance_body2cam'}); % portability from ABRAM v1.7
                obj.d_body2light = extract_struct(inputs.scene,{'d_body2light','distance_body2star'}); % portability from ABRAM v1.7
                obj.rpy_CSF2IAU = reshape(extract_struct(inputs.scene,{'rpy_CSF2IAU','rollpitchyaw_csf2iau'}, zeros(1, 3), true), 3, 1); % portability from ABRAM v1.7
                obj.rpy_CAMI2CAM = reshape(extract_struct(inputs.scene,{'rpy_CAMI2CAM','rollpitchyaw_cami2cam'}, zeros(1, 3), true), 3, 1); % portability from ABRAM v1.7

            elseif (isfield(inputs.scene,'pos_body2light_IAU') && isfield(inputs.scene,'pos_body2cam_IAU') && isfield(inputs.scene,'q_IAU2CAM')) || ...
                (isfield(inputs.scene,'position_body2star_iau') && isfield(inputs.scene,'position_body2cam_iau') && isfield(inputs.scene,'quaternion_iau2cam'))
                % IAU body-fixed inputs
                obj.pos_body2light_IAU = reshape(extract_struct(inputs.scene,{'pos_body2light_IAU','position_body2star_iau'}), 3, 1);  % portability from ABRAM v1.7
                obj.pos_body2cam_IAU = reshape(extract_struct(inputs.scene,{'pos_body2cam_IAU','position_body2cam_iau'}), 3, 1);  % portability from ABRAM v1.7
                obj.q_IAU2CAM = reshape(extract_struct(inputs.scene,{'q_IAU2CAM','quaternion_iau2cam'}), 4, 1);  % portability from ABRAM v1.7
            else
                error('abram:io','Please input the geometry as set A: phase_angle + d_body2cam + d_body2light (+ rpy_CSF2IAU + rpy_CAMI2CAM) or set B: pos_body2light_IAU + pos_body2cam_IAU + q_IAU2CAM')
            end

        end

        %% GETTERS
        function val = get.d_light2body(obj)
            val = obj.d_body2light;
        end
        
        function val = get.d_cam2body(obj)
            val = obj.d_body2cam;
        end
        
        function val = get.dir_body2cam_CSF(obj)
            val = [cos(obj.phase_angle); sin(obj.phase_angle); 0];
        end

        function val = get.dir_body2light_CSF(obj)
            % Constant
            val = obj.dir_light_CSF;
        end

        function val = get.pos_body2light_CSF(obj)
            val = obj.d_body2light*obj.dir_body2light_CSF;
        end

        function val = get.pos_body2cam_CSF(obj)
            val = obj.d_body2cam*obj.dir_body2cam_CSF;
        end

        function val = get.pos_light2body_CSF(obj)
            val = -obj.pos_body2light_CSF;
        end

        function val = get.pos_cam2body_CSF(obj)
            val = -obj.pos_body2cam_CSF;
        end

        function val = get.dir_light2body_CSF(obj)
            val = -obj.dir_body2light_CSF;
        end

        function val = get.dir_cam2body_CSF(obj)
            val = -obj.dir_body2cam_CSF;
        end

        function val = get.dir_cam2body_CAM(obj)
            val = obj.dcm_CSF2CAM*obj.dir_cam2body_CSF;
        end

        function val = get.dir_light2body_CAM(obj)
            val = obj.dcm_CSF2CAM*obj.dir_light2body_CSF;
        end

        function val = get.dcm_CSF2IAU(obj)
            if isempty(obj.rpy_CSF2IAU)
                val = [];
            else
                val = euler_to_dcm(obj.rpy_CSF2IAU);
            end
        end

        function val = get.dcm_CAMI2CAM(obj)
            if isempty(obj.rpy_CAMI2CAM)
                val = [];
            else
                val = euler_to_dcm(obj.rpy_CAMI2CAM);
            end
        end
        
        function val = get.dcm_CSF2CAMI(obj)
            % zCAMI_CSF = obj.dir_cam2body_CSF;
            % yCAMI_CSF = [0; 0; -1];
            % xCAMI_CSF = vecnormalize(cross(yCAMI_CSF, zCAMI_CSF));
            % val = [xCAMI_CSF, yCAMI_CSF, zCAMI_CSF]';
            [~, val] = cami(obj.dir_body2light_CSF, obj.dir_body2cam_CSF);
        end

        function val = get.dcm_CSF2CAM(obj)
            val = obj.dcm_CAMI2CAM*obj.dcm_CSF2CAMI;
        end

        function val = get.dcm_CAM2IAU(obj)
            val = obj.dcm_CSF2IAU*obj.dcm_CSF2CAM';
        end

        function val = get.ang_offpoint(obj)
            % Angle of body direction with respect to boresight
            val = acos(max(-1, min(1, dot(obj.dir_boresight_CAM, obj.dir_cam2body_CAM))));
        end
        
        function val = get.ang_offlight(obj)
            % Angle of light direction with respect to boresight
            val = acos(max(-1, min(1, dot(obj.dir_boresight_CAM, obj.dir_light2body_CAM))));
        end

        function val = get.pos_body2cam_IAU(obj) 
            val = obj.pos_body2cam_IAU;
            if isempty(val) && ~isempty(obj.pos_body2cam_CSF)
                val = obj.dcm_CSF2IAU*obj.pos_body2cam_CSF;
            end
        end

        function val = get.pos_body2light_IAU(obj)
            val = obj.pos_body2light_IAU;
            if isempty(val) && ~isempty(obj.pos_body2light_CSF)
                val = obj.dcm_CSF2IAU*obj.pos_body2light_CSF;
            end
        end

        function val = get.q_IAU2CAM(obj)
            if ~isempty(obj.dcm_CAM2IAU)
                val = dcm_to_quat(obj.dcm_CAM2IAU') ;
            else
                val = obj.q_IAU2CAM;
            end
        end

        function val = get.dir_body2cam_IAU(obj)
            val = vecnormalize(obj.pos_body2cam_IAU);
        end

        function val = get.dir_body2light_IAU(obj)
            val = vecnormalize(obj.pos_body2light_IAU);
        end

        function val = get.sph_body2cam_IAU(obj)
            val = sph_coord(obj.dcm_CSF2IAU*obj.pos_body2cam_CSF);
        end

        function val = get.sph_body2light_IAU(obj)
            val = sph_coord(obj.dcm_CSF2IAU*obj.pos_body2light_CSF);
        end

        %% SETTERS
        function obj = set.phase_angle(obj, val)
            obj.phase_angle = wrapToPi(val);             % Wrap
            isCalled = check_inside_call_by({'scene.scene','scene.set.pos_body2cam_IAU','scene.set.pos_body2light_IAU'});
            if ~isCalled
                % If user external input, modify the position of camera and light in IAU 
                dir_body2cam_IAU_new = obj.dcm_CSF2IAU*obj.dir_body2cam_CSF;
                obj.pos_body2cam_IAU = obj.d_body2cam*dir_body2cam_IAU_new;
                dir_body2light_IAU_new = obj.dcm_CSF2IAU*obj.dir_body2light_CSF;
                obj.pos_body2light_IAU = obj.d_body2light*dir_body2light_IAU_new;
            end
        end
   
        function obj = set.d_body2cam(obj, val)
            obj.d_body2cam = val;
            isCalled = check_inside_call_by({'scene.scene','scene.set.pos_body2cam_IAU'});
            if ~isCalled
                % If user external input, modify the position of camera in IAU 
                obj.pos_body2cam_IAU = obj.d_body2cam*obj.dir_body2cam_IAU;
            end
        end
                
        function obj = set.d_body2light(obj, val)
            obj.d_body2light = val;
            isCalled = check_inside_call_by({'scene.scene','scene.set.pos_body2light_IAU'});
            if ~isCalled
                % If user external input, modify the position of light in IAU 
                obj.pos_body2light_IAU = obj.d_body2light*obj.dir_body2light_IAU;
            end
        end

        function obj = set.pos_body2light_IAU(obj, val)
            % Set new light
            obj.pos_body2light_IAU = val;
            obj.d_body2light = norm(val);
            isCalled = check_inside_call_by({'scene.set.phase_angle','scene.set.d_body2light'});
            if ~isCalled & ~isempty(obj.dir_body2cam_IAU)
                % Modify phase angle and CSF frame if it was externally
                % modified by the user
                [obj.phase_angle, q_IAU2CSF] = dir2phase(val/norm(val), obj.dir_body2cam_IAU);
                obj.rpy_CSF2IAU = quat_to_euler(quat_conj(q_IAU2CSF));
            end
        end

        function obj = set.pos_body2cam_IAU(obj, val)
            % Set new camera
            obj.pos_body2cam_IAU = val;
            obj.d_body2cam = norm(val);
            isCalled = check_inside_call_by({'scene.set.phase_angle','scene.set.d_body2cam'});
            if ~isCalled & ~isempty(obj.dir_body2light_IAU)
                % Modify phase angle and CSF frame if it was externally
                % modified by the user
                [obj.phase_angle, q_IAU2CSF] = dir2phase(obj.dir_body2light_IAU, val/norm(val));
                obj.rpy_CSF2IAU = quat_to_euler(quat_conj(q_IAU2CSF));
            end
        end
        
        function obj = set.q_IAU2CAM(obj, val)
            if abs(norm(val) - 1) > 1e-6
                warning('abram:scene','The provided quaternion will be normalized as its norm is different from 1.')
                obj.q_IAU2CAM = val./norm(val);
            else
                obj.q_IAU2CAM = val;
            end
            dcm_CAMI2IAU = obj.dcm_CSF2IAU*obj.dcm_CSF2CAMI';
            obj.rpy_CAMI2CAM = dcm_to_euler(quat_to_dcm(val)*dcm_CAMI2IAU);
        end
        
        %% UTILS
        function obj = point_camera(obj, lon, lat)
            % Point camera such to have a specific longitude/latitude coordinate
            % at the boresight of the camera and the north pole at the top of the image.

            % Create ideal camera orientation
            zCami_IAU = -cart_coord([1; lon; lat]);
            northPole_IAU = [0; 0; 1];
            xCami_IAU = cross(zCami_IAU, northPole_IAU);
            xCami_IAU = xCami_IAU/norm(xCami_IAU);
            yCami_IAU = cross(zCami_IAU, xCami_IAU);
            yCami_IAU = yCami_IAU/norm(yCami_IAU);
            dcm_CAMI2IAU = [xCami_IAU, yCami_IAU, zCami_IAU];
            % Change camera position (plus phase angle and CSF frame inside the set method)
            obj.pos_body2cam_IAU = cart_coord([obj.d_body2cam; lon; lat]);
            % Set camera orientation to old ideal camera orientation
            obj.q_IAU2CAM = dcm_to_quat(dcm_CAMI2IAU');
        end

        function obj = point_light(obj, lon, lat)
            % Point light to a specific longitude/latitude coordinate.

            % Save ideal camera orientation
            dcm_CAMI2IAU = obj.dcm_CAM2IAU*obj.dcm_CAMI2CAM;
            % Change light position (plus phase angle and CSF frame inside the set method)
            obj.pos_body2light_IAU = cart_coord([obj.d_body2light; lon; lat]);
            % Set camera orientation to old ideal camera orientation
            obj.q_IAU2CAM = dcm_to_quat(dcm_CAMI2IAU');
        end

    end
end
